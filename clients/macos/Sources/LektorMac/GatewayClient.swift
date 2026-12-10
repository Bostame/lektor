import Foundation

enum GatewayError: LocalizedError {
    case invalidURL
    case httpError(Int, String)
    case emptyInput

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid Gateway URL. Check Settings."
        case .httpError(let code, let detail):
            return "Gateway returned HTTP \(code): \(detail)"
        case .emptyInput:
            return "No text found to rewrite."
        }
    }
}

final class GatewayClient {
    private let session: URLSession

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 30
        self.session = URLSession(configuration: cfg)
    }

    func fetchProviders(baseURL: String, apiKey: String) async throws -> [ProviderInfo] {
        guard let url = URL(string: "\(baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/v1/providers") else {
            throw GatewayError.invalidURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        if !apiKey.isEmpty {
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }

        let (data, resp) = try await session.data(for: req)
        try validate(resp: resp, data: data)
        return try JSONDecoder().decode([ProviderInfo].self, from: data)
    }

    func rewrite(
        baseURL: String,
        apiKey: String,
        text: String,
        mode: RewriteMode,
        language: LanguageCode,
        formality: FormalityLevel,
        provider: String?
    ) async throws -> RewriteResponsePayload {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw GatewayError.emptyInput }

        guard let url = URL(string: "\(baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/v1/rewrite") else {
            throw GatewayError.invalidURL
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !apiKey.isEmpty {
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }

        let payload = RewriteRequestPayload(
            text: text,
            mode: mode.rawValue,
            language: language.rawValue,
            formality: formality.rawValue,
            provider: (provider?.isEmpty == false) ? provider : nil,
            preserveFormatting: true
        )
        req.httpBody = try JSONEncoder().encode(payload)

        let (data, resp) = try await session.data(for: req)
        try validate(resp: resp, data: data)
        return try JSONDecoder().decode(RewriteResponsePayload.self, from: data)
    }

    /// Streams token deltas over SSE (/v1/rewrite/stream) for fast time-to-first-token,
    /// then delivers the final RewriteResponsePayload with word-level diffs.
    func rewriteStream(
        baseURL: String,
        apiKey: String,
        text: String,
        mode: RewriteMode,
        language: LanguageCode,
        formality: FormalityLevel,
        provider: String?,
        onDelta: @escaping @MainActor (String) -> Void
    ) async throws -> RewriteResponsePayload {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw GatewayError.emptyInput }

        guard let url = URL(string: "\(baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/v1/rewrite/stream") else {
            throw GatewayError.invalidURL
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        if !apiKey.isEmpty {
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }

        let payload = RewriteRequestPayload(
            text: text,
            mode: mode.rawValue,
            language: language.rawValue,
            formality: formality.rawValue,
            provider: (provider?.isEmpty == false) ? provider : nil,
            preserveFormatting: true
        )
        req.httpBody = try JSONEncoder().encode(payload)

        let (bytes, resp) = try await session.bytes(for: req)
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw GatewayError.httpError(http.statusCode, "Streaming request failed")
        }

        var currentEvent = ""
        var finalResult: RewriteResponsePayload?

        struct DeltaChunk: Decodable { let delta: String }

        for try await line in bytes.lines {
            if line.hasPrefix("event:") {
                currentEvent = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("data:") {
                let raw = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                guard let jsonData = raw.data(using: .utf8) else { continue }
                if currentEvent == "delta",
                   let chunk = try? JSONDecoder().decode(DeltaChunk.self, from: jsonData) {
                    await onDelta(chunk.delta)
                } else if currentEvent == "done",
                          let done = try? JSONDecoder().decode(RewriteResponsePayload.self, from: jsonData) {
                    finalResult = done
                }
            }
        }

        if let finalResult {
            return finalResult
        }
        // Fallback to non-streaming if server closed before 'done'
        return try await rewrite(
            baseURL: baseURL,
            apiKey: apiKey,
            text: text,
            mode: mode,
            language: language,
            formality: formality,
            provider: provider
        )
    }

    private func validate(resp: URLResponse, data: Data) throws {
        guard let http = resp as? HTTPURLResponse else { return }
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw GatewayError.httpError(http.statusCode, body)
        }
    }
}

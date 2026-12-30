import Foundation
import LektorCore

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

private final class NoRedirectSessionDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

final class GatewayClient {
    let session: URLSession
    private let noRedirectDelegate = NoRedirectSessionDelegate()

    init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.urlCache = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpCookieAcceptPolicy = .never
        cfg.httpShouldSetCookies = false
        cfg.timeoutIntervalForRequest = 30
        self.session = URLSession(configuration: cfg, delegate: noRedirectDelegate, delegateQueue: nil)
    }

    func fetchProviders(baseURL: String, apiKey: String) async throws -> [ProviderInfo] {
        let cleanBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if Self.validateEndpointURL(cleanBase, requireHTTPSForPublicHost: !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) != nil {
            throw GatewayError.invalidURL
        }
        guard let url = URL(string: "\(cleanBase)/v1/providers") else {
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

    private struct GatewayCheckResponse: Decodable {
        let engine: String
        let hints: [GatewayCheckHint]
    }

    private struct GatewayCheckHint: Decodable {
        let utf16Offset: Int
        let utf16Length: Int
        let original: String
        let suggestion: String
        let message: String
        let kind: String
        let rule: String
        let isAutoFixable: Bool

        enum CodingKeys: String, CodingKey {
            case original, suggestion, message, kind, rule
            case utf16Offset = "utf16_offset"
            case utf16Length = "utf16_length"
            case isAutoFixable = "is_auto_fixable"
        }
    }

    /// Queries optional offline Tier-2 grammar engines (LanguageTool EN+DE or Harper EN) on Lektor Gateway.
    /// Returns nil silently if Gateway is unreachable or has no deep engine configured.
    func checkGrammar(
        baseURL: String,
        apiKey: String,
        text: String,
        language: LanguageCode,
        ignoredWords: Set<String>
    ) async -> (engine: String, hints: [LocalHint])? {
        let cleanBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard Self.validateEndpointURL(cleanBase, requireHTTPSForPublicHost: !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) == nil,
              let url = URL(string: "\(cleanBase)/v1/check") else {
            return nil
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 4
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !apiKey.isEmpty {
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        var body: [String: Any] = ["text": text, "language": language.rawValue]
        if !ignoredWords.isEmpty {
            body["protected_terms"] = Array(ignoredWords).prefix(50).map { $0 }
        }
        guard let encoded = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        req.httpBody = encoded

        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return nil
            }
            let decoded = try JSONDecoder().decode(GatewayCheckResponse.self, from: data)
            guard decoded.engine != "none" else { return nil }

            let nsLen = (text as NSString).length
            let mapped: [LocalHint] = decoded.hints.enumerated().compactMap { idx, item in
                guard item.utf16Offset >= 0,
                      item.utf16Length > 0,
                      item.utf16Offset + item.utf16Length <= nsLen else {
                    return nil
                }
                let lowered = item.original.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if ignoredWords.contains(lowered) { return nil }
                let kind: LocalHintKind = {
                    if item.kind == "spelling" { return .spelling }
                    if item.kind == "formatting" || item.rule.lowercased() == "spaces" { return .format }
                    return .grammar
                }()
                return LocalHint(
                    id: "\(decoded.engine):\(item.rule):\(item.utf16Offset):\(item.utf16Length):\(idx)",
                    range: NSRange(location: item.utf16Offset, length: item.utf16Length),
                    original: item.original,
                    suggestion: item.suggestion,
                    kind: kind,
                    reason: item.message,
                    isAutoFixable: item.isAutoFixable
                )
            }
            return (decoded.engine, mapped)
        } catch {
            return nil
        }
    }

    func rewrite(
        baseURL: String,
        apiKey: String,
        text: String,
        mode: RewriteMode,
        language: LanguageCode,
        languagePair: [LanguageCode] = [.en, .de],
        formality: FormalityLevel,
        provider: String?,
        explain: Bool = false,
        instruction: String? = nil,
        protectedTerms: [String] = []
    ) async throws -> RewriteResponsePayload {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw GatewayError.emptyInput }

        let cleanBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if let err = Self.validateEndpointURL(cleanBase, requireHTTPSForPublicHost: !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
            throw GatewayError.httpError(400, err)
        }
        guard let url = URL(string: "\(cleanBase)/v1/rewrite") else {
            throw GatewayError.invalidURL
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !apiKey.isEmpty {
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }

        let cleanInst = Self.sanitizeInstruction(instruction)
        let cleanTerms = Self.sanitizeProtectedTerms(protectedTerms)
        let pairCodes = Self.normalizedPair(languagePair).map(\.rawValue)
        let payload = RewriteRequestPayload(
            text: text,
            mode: mode.rawValue,
            language: language.rawValue,
            languagePair: pairCodes,
            formality: formality.rawValue,
            provider: (provider?.isEmpty == false) ? provider : nil,
            preserveFormatting: true,
            explain: explain,
            instruction: cleanInst.isEmpty ? nil : cleanInst,
            protectedTerms: cleanTerms.isEmpty ? nil : cleanTerms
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
        languagePair: [LanguageCode] = [.en, .de],
        formality: FormalityLevel,
        provider: String?,
        explain: Bool = false,
        instruction: String? = nil,
        protectedTerms: [String] = [],
        onDelta: @escaping @MainActor (String) -> Void
    ) async throws -> RewriteResponsePayload {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw GatewayError.emptyInput }

        let cleanBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if let err = Self.validateEndpointURL(cleanBase, requireHTTPSForPublicHost: !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
            throw GatewayError.httpError(400, err)
        }
        guard let url = URL(string: "\(cleanBase)/v1/rewrite/stream") else {
            throw GatewayError.invalidURL
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        if !apiKey.isEmpty {
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }

        let cleanInst = Self.sanitizeInstruction(instruction)
        let cleanTerms = Self.sanitizeProtectedTerms(protectedTerms)
        let pairCodes = Self.normalizedPair(languagePair).map(\.rawValue)
        let payload = RewriteRequestPayload(
            text: text,
            mode: mode.rawValue,
            language: language.rawValue,
            languagePair: pairCodes,
            formality: formality.rawValue,
            provider: (provider?.isEmpty == false) ? provider : nil,
            preserveFormatting: true,
            explain: explain,
            instruction: cleanInst.isEmpty ? nil : cleanInst,
            protectedTerms: cleanTerms.isEmpty ? nil : cleanTerms
        )
        req.httpBody = try JSONEncoder().encode(payload)

        let (bytes, resp) = try await session.bytes(for: req)
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw GatewayError.httpError(http.statusCode, "Streaming request failed")
        }

        var currentEvent = ""
        var finalResult: RewriteResponsePayload?
        var streamBytes = 0
        let maxSSEBytes = 262_144

        struct DeltaChunk: Decodable { let delta: String }
        struct ErrorChunk: Decodable { let detail: String? }

        for try await line in bytes.lines {
            streamBytes += line.utf8.count
            if streamBytes > maxSSEBytes {
                throw GatewayError.httpError(413, "Streaming response exceeded safety size limit.")
            }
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
                } else if currentEvent == "error" {
                    let msg = (try? JSONDecoder().decode(ErrorChunk.self, from: jsonData))?.detail
                        ?? "Gateway streaming error"
                    throw GatewayError.httpError(502, msg)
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
            languagePair: languagePair,
            formality: formality,
            provider: provider,
            explain: explain,
            instruction: instruction,
            protectedTerms: protectedTerms
        )
    }

    // MARK: - Domain Guardrail Forwarding (implemented in pure LektorCore.PromptGuardrails)

    static func sanitizeInstruction(_ raw: String?) -> String {
        PromptGuardrails.sanitizeInstruction(raw)
    }

    static func sanitizeProtectedTerms(_ terms: [String]) -> [String] {
        PromptGuardrails.sanitizeProtectedTerms(terms)
    }

    static func stripChatPreamble(_ text: String) -> String {
        PromptGuardrails.stripChatPreamble(text)
    }

    static func validateEndpointURL(_ raw: String, requireHTTPSForPublicHost: Bool = false) -> String? {
        PromptGuardrails.validateEndpointURL(raw, requireHTTPSForPublicHost: requireHTTPSForPublicHost)
    }

    static func isPrivateOrLocalHost(_ host: String) -> Bool {
        PromptGuardrails.isPrivateOrLocalHost(host)
    }

    // MARK: - Reasoning Effort Cache & HTTP Validation

    private static let effortCacheLock = NSLock()
    private static var effortCache: [String: String?] = [:]

    static func cachedReasoningEffort(for key: String) -> String?? {
        effortCacheLock.lock()
        defer { effortCacheLock.unlock() }
        return effortCache[key]
    }

    static func storeReasoningEffort(_ effort: String?, for key: String) {
        effortCacheLock.lock()
        defer { effortCacheLock.unlock() }
        if effortCache.count >= 128 { effortCache.removeAll() }
        effortCache[key] = effort
    }

    func validate(resp: URLResponse, data: Data) throws {
        guard let http = resp as? HTTPURLResponse else { return }
        guard (200..<300).contains(http.statusCode) else {
            let extracted = PromptGuardrails.extractAPIErrorMessage(from: data)
            let detail = extracted.isEmpty ? "HTTP \(http.statusCode)" : PromptGuardrails.sanitizeErrorDetail(extracted)
            throw GatewayError.httpError(http.statusCode, detail)
        }
    }
}

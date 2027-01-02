import Foundation
import LektorCore

private final class LocalNoRedirectDelegate: NSObject, URLSessionTaskDelegate {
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

/// Strictly loopback (`127.0.0.1`) network scanner for locally installed AI engines
/// (Ollama `:11434`, LM Studio `:1234`, Apple MLX / llama.cpp `:8080`). Never scans LAN.
/// Uses pure JSON parsing and model ranking from `LektorCore.LocalAIDiscovery`.
enum LocalAIDiscoveryService {
    static func discoverLocalServers() async -> [DiscoveredLocalServer] {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 0.75
        config.timeoutIntervalForResource = 0.9
        let session = URLSession(configuration: config, delegate: LocalNoRedirectDelegate(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        struct Probe {
            let id: String
            let label: String
            let probeURL: String
            let baseURL: String
            let isOllama: Bool
        }
        let probes: [Probe] = [
            Probe(
                id: "ollama",
                label: "Ollama",
                probeURL: "http://127.0.0.1:11434/api/tags",
                baseURL: "http://127.0.0.1:11434/v1",
                isOllama: true
            ),
            Probe(
                id: "lmstudio",
                label: "LM Studio",
                probeURL: "http://127.0.0.1:1234/v1/models",
                baseURL: "http://127.0.0.1:1234/v1",
                isOllama: false
            ),
            Probe(
                id: "mlx",
                label: "Local MLX / llama.cpp",
                probeURL: "http://127.0.0.1:8080/v1/models",
                baseURL: "http://127.0.0.1:8080/v1",
                isOllama: false
            ),
        ]

        var found: [DiscoveredLocalServer] = []
        await withTaskGroup(of: (Int, DiscoveredLocalServer?).self) { group in
            for (idx, probe) in probes.enumerated() {
                group.addTask {
                    guard let url = URL(string: probe.probeURL) else { return (idx, nil) }
                    var req = URLRequest(url: url)
                    req.httpMethod = "GET"
                    req.cachePolicy = .reloadIgnoringLocalCacheData
                    do {
                        let (data, resp) = try await session.data(for: req)
                        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                            return (idx, nil)
                        }
                        let models = probe.isOllama
                            ? LocalAIDiscovery.parseOllamaTagsJSON(data)
                            : LocalAIDiscovery.parseOpenAIModelsJSON(data)
                        guard !models.isEmpty else { return (idx, nil) }
                        return (
                            idx,
                            DiscoveredLocalServer(
                                id: probe.id,
                                label: probe.label,
                                baseURL: probe.baseURL,
                                models: models,
                                recommendedModel: LocalAIDiscovery.pickRecommendedModel(from: models)
                            )
                        )
                    } catch {
                        return (idx, nil)
                    }
                }
            }
            var ordered: [(Int, DiscoveredLocalServer)] = []
            for await (idx, item) in group {
                if let item { ordered.append((idx, item)) }
            }
            found = ordered.sorted(by: { $0.0 < $1.0 }).map(\.1)
        }
        return found
    }

    /// Returns `true` when Ollama responds on `http://127.0.0.1:11434/api/tags` (even with 0 models installed).
    static func isOllamaRunning() async -> Bool {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 0.75
        config.timeoutIntervalForResource = 0.9
        let session = URLSession(configuration: config, delegate: LocalNoRedirectDelegate(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        guard let url = URL(string: "http://127.0.0.1:11434/api/tags") else { return false }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (_, resp) = try await session.data(for: req)
            return (resp as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } ?? false
        } catch {
            return false
        }
    }

    static func systemRamGB() -> Int {
        Int(ProcessInfo.processInfo.physicalMemory / 1_073_741_824)
    }

    enum PullError: LocalizedError {
        case disallowedModel
        case unreachable
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .disallowedModel:
                return "Model is not in Lektor's curated Ollama allowlist."
            case .unreachable:
                return "Could not reach Ollama on 127.0.0.1:11434."
            case .failed(let msg):
                return msg
            }
        }
    }

    /// Streams `POST http://127.0.0.1:11434/api/pull` for one of Lektor's curated models.
    static func pullOllamaModel(
        _ model: String,
        onProgress: @Sendable @escaping (OllamaPullProgress) -> Void
    ) async throws {
        guard LocalAIDiscovery.isAllowedOllamaPullModel(model) else {
            throw PullError.disallowedModel
        }
        guard let url = URL(string: "http://127.0.0.1:11434/api/pull") else {
            throw PullError.unreachable
        }
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 3600
        let session = URLSession(configuration: config, delegate: LocalNoRedirectDelegate(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["name": model, "stream": true])

        let (bytes, resp): (URLSession.AsyncBytes, URLResponse)
        do {
            (bytes, resp) = try await session.bytes(for: req)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw PullError.unreachable
        }
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw PullError.unreachable
        }

        var sawSuccess = false
        for try await line in bytes.lines {
            try Task.checkCancellation()
            guard let progress = LocalAIDiscovery.parseOllamaPullProgressLine(line) else {
                continue
            }
            if let err = progress.error {
                throw PullError.failed(err)
            }
            if progress.status.lowercased() == "success" {
                sawSuccess = true
            }
            onProgress(progress)
        }
        if !sawSuccess {
            throw PullError.failed("Ollama model download ended before completion.")
        }
    }
}

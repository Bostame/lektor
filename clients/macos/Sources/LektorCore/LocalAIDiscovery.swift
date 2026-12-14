import Foundation

public struct DiscoveredLocalServer: Sendable, Equatable, Identifiable {
    public let id: String        // "ollama" | "lmstudio" | "mlx"
    public let label: String     // "Ollama" | "LM Studio" | "Local MLX / llama.cpp"
    public let baseURL: String   // OpenAI-compatible /v1 endpoint
    public let models: [String]
    public let recommendedModel: String

    public init(
        id: String,
        label: String,
        baseURL: String,
        models: [String],
        recommendedModel: String
    ) {
        self.id = id
        self.label = label
        self.baseURL = baseURL
        self.models = models
        self.recommendedModel = recommendedModel
    }
}

/// Strictly loopback (`127.0.0.1`) auto-discovery for locally installed AI engines
/// (Ollama `:11434`, LM Studio `:1234`, Apple MLX / llama.cpp `:8080`). Never scans LAN.
public enum LocalAIDiscovery {
    private static let embeddingKeywords = ["embed", "bge-", "minilm", "rerank", "nomic-embed", "mxbai-embed"]

    /// Parses Ollama `GET /api/tags` JSON (`{"models":[{"name":"qwen2.5:7b-instruct"}]}`).
    public static func parseOllamaTagsJSON(_ data: Data) -> [String] {
        struct ModelItem: Decodable { let name: String? }
        struct Payload: Decodable { let models: [ModelItem]? }
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data) else { return [] }
        return sanitizeModelNames((payload.models ?? []).compactMap(\.name))
    }

    /// Parses OpenAI-compatible `GET /v1/models` JSON (`{"data":[{"id":"..."}]}`).
    public static func parseOpenAIModelsJSON(_ data: Data) -> [String] {
        struct ModelItem: Decodable { let id: String? }
        struct Payload: Decodable { let data: [ModelItem]? }
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data) else { return [] }
        return sanitizeModelNames((payload.data ?? []).compactMap(\.id))
    }

    /// Filters out embedding/reranker models and deduplicates while preserving order.
    public static func sanitizeModelNames(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for item in raw {
            let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let lower = trimmed.lowercased()
            if embeddingKeywords.contains(where: { lower.contains($0) }) { continue }
            if seen.insert(trimmed).inserted {
                out.append(trimmed)
            }
        }
        return out
    }

    /// Picks the strongest EN + DE writing model from a list of installed local models.
    public static func pickRecommendedModel(from models: [String]) -> String {
        guard !models.isEmpty else { return "" }
        let preferredPrefixes = ["qwen2.5", "qwen3", "gemma3", "gemma2", "mistral", "ministral", "llama3", "phi4"]
        for prefix in preferredPrefixes {
            if let match = models.first(where: { $0.lowercased().contains(prefix) }) {
                return match
            }
        }
        return models[0]
    }

    public static func discoverLocalServers() async -> [DiscoveredLocalServer] {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 0.75
        config.timeoutIntervalForResource = 0.9
        let session = URLSession(configuration: config)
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
                            ? parseOllamaTagsJSON(data)
                            : parseOpenAIModelsJSON(data)
                        guard !models.isEmpty else { return (idx, nil) }
                        return (
                            idx,
                            DiscoveredLocalServer(
                                id: probe.id,
                                label: probe.label,
                                baseURL: probe.baseURL,
                                models: models,
                                recommendedModel: pickRecommendedModel(from: models)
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
}

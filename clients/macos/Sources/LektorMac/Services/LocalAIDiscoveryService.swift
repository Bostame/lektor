import Foundation
import LektorCore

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
}

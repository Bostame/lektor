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
    private static let nonChatModelPattern = #"(?:embed|bge-|minilm|rerank|whisper|(?:^|[-_])tts(?:$|[-_])|dall-e|imagen|veo|lyria|sora|moderation|audio|realtime|transcribe|text-embedding|image-generation|-image(?:-|$)|computer-use|robotics|deep-research|aqa)"#

    /// Returns `true` for specialized non-text-chat models (TTS, image/video/audio generation,
    /// embeddings, moderation, transcription, robotics, etc.) that cannot answer `/chat/completions`.
    public static func isNonChatModel(_ id: String) -> Bool {
        id.range(of: nonChatModelPattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Picks the best text-chat model from a live `/models` list, preferring the provider's
    /// configured default, then a fast stable chat model, before falling back to the first entry.
    public static func pickPreferredChatModel(from models: [String], preferredDefault: String = "") -> String {
        guard !models.isEmpty else { return "" }
        let cleanDefault = preferredDefault.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanDefault.isEmpty,
           let exact = models.first(where: { $0.caseInsensitiveCompare(cleanDefault) == .orderedSame }) {
            return exact
        }
        let stableModels = models.filter {
            let lower = $0.lowercased()
            return !lower.contains("preview") && !lower.contains("exp")
        }
        let pool = stableModels.isEmpty ? models : stableModels
        let preferredHints = ["flash-lite", "flash", "gpt-4o-mini", "gpt-4.1-mini", "haiku", "mistral-small", "qwen2.5", "qwen3"]
        for hint in preferredHints {
            if let match = pool.first(where: { $0.lowercased().contains(hint) }) {
                return match
            }
        }
        return pool[0]
    }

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
}

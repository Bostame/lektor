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

    public static let curatedOllamaModels: [CuratedOllamaModel] = [
        CuratedOllamaModel(id: "qwen2.5:3b", tier: "lite", sizeLabel: "~1.9 GB", ramHint: "8 GB RAM"),
        CuratedOllamaModel(id: "qwen2.5:7b-instruct", tier: "balanced", sizeLabel: "~4.7 GB", ramHint: "16 GB+ RAM"),
    ]

    public static func isAllowedOllamaPullModel(_ model: String) -> Bool {
        curatedOllamaModels.contains { $0.id == model }
    }

    public static func recommendedOllamaTier(forSystemRamGB ramGB: Int) -> String {
        (ramGB > 0 && ramGB < 14) ? "lite" : "balanced"
    }

    public static func parseOllamaPullProgressLine(_ line: String) -> OllamaPullProgress? {
        guard let data = line.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
              !data.isEmpty else {
            return nil
        }
        struct RawLine: Decodable {
            let status: String?
            let total: Int64?
            let completed: Int64?
            let error: String?
        }
        guard let parsed = try? JSONDecoder().decode(RawLine.self, from: data) else {
            return nil
        }
        let status = (parsed.status ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let err = parsed.error?.trimmingCharacters(in: .whitespacesAndNewlines)
        let total = parsed.total ?? 0
        let completed = parsed.completed ?? 0
        let percent: Double? = total > 0
            ? min(1.0, max(0.0, Double(completed) / Double(total)))
            : (status.lowercased() == "success" ? 1.0 : nil)
        return OllamaPullProgress(
            status: status,
            completed: completed,
            total: total,
            percent: percent,
            error: (err?.isEmpty == false) ? err : nil
        )
    }
}

public struct CuratedOllamaModel: Sendable, Equatable, Identifiable {
    public let id: String
    public let tier: String
    public let sizeLabel: String
    public let ramHint: String

    public init(id: String, tier: String, sizeLabel: String, ramHint: String) {
        self.id = id
        self.tier = tier
        self.sizeLabel = sizeLabel
        self.ramHint = ramHint
    }
}

public struct OllamaPullProgress: Sendable, Equatable {
    public let status: String
    public let completed: Int64
    public let total: Int64
    public let percent: Double?
    public let error: String?

    public init(status: String, completed: Int64, total: Int64, percent: Double?, error: String?) {
        self.status = status
        self.completed = completed
        self.total = total
        self.percent = percent
        self.error = error
    }
}

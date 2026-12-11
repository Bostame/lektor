import Foundation

enum RewriteMode: String, CaseIterable, Identifiable, Codable {
    case fixGrammar = "fix_grammar"
    case improveClarity = "improve_clarity"
    case concise = "concise"
    case professional = "professional"
    case casual = "casual"
    case academic = "academic"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .fixGrammar: return "Fix Grammar"
        case .improveClarity: return "Improve Clarity"
        case .concise: return "Make Concise"
        case .professional: return "Professional"
        case .casual: return "Casual"
        case .academic: return "Academic"
        }
    }

    var shortLabel: String {
        switch self {
        case .fixGrammar: return "Fix"
        case .improveClarity: return "Clarity"
        case .concise: return "Concise"
        case .professional: return "Formal"
        case .casual: return "Casual"
        case .academic: return "Academic"
        }
    }
}

enum LanguageCode: String, CaseIterable, Identifiable, Codable {
    case auto = "auto"
    case en = "en"
    case de = "de"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: return "Auto (EN / DE)"
        case .en: return "English"
        case .de: return "Deutsch"
        }
    }
}

enum FormalityLevel: String, CaseIterable, Identifiable, Codable {
    case auto = "auto"
    case formal = "formal"
    case informal = "informal"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: return "Auto"
        case .formal: return "Formal (Sie)"
        case .informal: return "Informal (du)"
        }
    }
}

struct ProviderInfo: Identifiable, Codable, Hashable {
    let id: String
    let label: String
    let model: String
    let isDefault: Bool

    enum CodingKeys: String, CodingKey {
        case id, label, model
        case isDefault = "is_default"
    }
}

struct DiffOp: Identifiable, Codable {
    let id = UUID()
    let op: String
    let text: String

    enum CodingKeys: String, CodingKey {
        case op, text
    }
}

struct RewriteRequestPayload: Codable {
    let text: String
    let mode: String
    let language: String
    let formality: String
    let provider: String?
    let preserveFormatting: Bool

    enum CodingKeys: String, CodingKey {
        case text, mode, language, formality, provider
        case preserveFormatting = "preserve_formatting"
    }
}

struct RewriteResponsePayload: Codable {
    let requestId: String
    let mode: String
    let language: String
    let provider: String
    let model: String
    let originalText: String
    let rewrittenText: String
    let changed: Bool
    let diffs: [DiffOp]
    let latencyMs: Int

    enum CodingKeys: String, CodingKey {
        case mode, language, provider, model, changed, diffs
        case requestId = "request_id"
        case originalText = "original_text"
        case rewrittenText = "rewritten_text"
        case latencyMs = "latency_ms"
    }
}

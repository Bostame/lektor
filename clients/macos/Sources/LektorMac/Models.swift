import Foundation

enum LektorLimits {
    static let maxAIInputChars = 8_000
    static let warnAIInputChars = 6_500
    static let maxLocalCheckChars = 12_000
}

enum ConnectionMode: String, CaseIterable, Identifiable, Codable {
    case offline = "offline"
    case direct = "direct"
    case gateway = "gateway"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .offline: return "Local Only (0 ms · Offline)"
        case .direct: return "Direct AI / Local Ollama (No Server)"
        case .gateway: return "Lektor Gateway (Optional Self-Hosted)"
        }
    }
}

enum DirectProviderPreset: String, CaseIterable, Identifiable, Codable {
    case ollama = "ollama"
    case custom = "custom"
    case gemini = "gemini"
    case claude = "claude"
    case openai = "openai"
    case mistral = "mistral"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .ollama: return "Local Ollama (Laptop)"
        case .custom: return "Custom Server / API"
        case .gemini: return "Google Gemini"
        case .claude: return "Anthropic Claude"
        case .openai: return "OpenAI"
        case .mistral: return "Mistral AI"
        }
    }

    var shortLabel: String {
        switch self {
        case .ollama: return "Ollama"
        case .custom: return "Custom API"
        case .gemini: return "Gemini"
        case .claude: return "Claude"
        case .openai: return "OpenAI"
        case .mistral: return "Mistral"
        }
    }

    var defaultBaseURL: String {
        switch self {
        case .ollama: return "http://127.0.0.1:11434/v1"
        case .custom: return "http://127.0.0.1:1234/v1"
        case .gemini: return "https://generativelanguage.googleapis.com/v1beta/openai"
        case .claude: return "https://api.anthropic.com"
        case .openai: return "https://api.openai.com/v1"
        case .mistral: return "https://api.mistral.ai/v1"
        }
    }

    var defaultModel: String {
        switch self {
        case .ollama: return "qwen2.5:7b-instruct"
        case .custom: return "local-model"
        case .gemini: return "gemini-3.5-flash-lite"
        case .claude: return "claude-3-5-haiku-latest"
        case .openai: return "gpt-4o-mini"
        case .mistral: return "mistral-small-latest"
        }
    }

    var requiresBaseURLInput: Bool {
        self == .ollama || self == .custom
    }

    var showsAPIKeyInput: Bool {
        self != .ollama
    }
}

/// Optional per-pillar routing override (keeps default single-provider UX simple
/// while allowing power users to split Fix / Rewrite / Translate — e.g. Local Ollama
/// for Fix, Claude for Rewrite, DeepL API for Translate).
enum ActionRoute: String, CaseIterable, Identifiable, Codable {
    case inherit = "default"
    case offline = "offline"
    case deepl = "deepl"
    case ollama = "ollama"
    case gemini = "gemini"
    case claude = "claude"
    case openai = "openai"
    case mistral = "mistral"
    case custom = "custom"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .inherit: return "Default Provider"
        case .offline: return "Offline Only (0 ms)"
        case .deepl: return "DeepL Translate API"
        case .ollama: return "Local Ollama"
        case .gemini: return "Google Gemini"
        case .claude: return "Anthropic Claude"
        case .openai: return "OpenAI"
        case .mistral: return "Mistral AI"
        case .custom: return "Custom Server / API"
        }
    }

    var directPreset: DirectProviderPreset? {
        switch self {
        case .ollama: return .ollama
        case .gemini: return .gemini
        case .claude: return .claude
        case .openai: return .openai
        case .mistral: return .mistral
        case .custom: return .custom
        default: return nil
        }
    }

    static func options(for tab: PrimaryTab) -> [ActionRoute] {
        switch tab {
        case .fix:
            return [.inherit, .offline, .ollama, .gemini, .claude, .openai, .mistral, .custom]
        case .rewrite:
            return [.inherit, .ollama, .gemini, .claude, .openai, .mistral, .custom]
        case .translate:
            return [.inherit, .deepl, .ollama, .gemini, .claude, .openai, .mistral, .custom]
        }
    }
}

enum PrimaryTab: String, CaseIterable, Identifiable {
    case fix = "fix"
    case rewrite = "rewrite"
    case translate = "translate"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .fix: return "Fix"
        case .rewrite: return "Rewrite"
        case .translate: return "Translate"
        }
    }

    var icon: String {
        switch self {
        case .fix: return "checkmark.circle"
        case .rewrite: return "pencil"
        case .translate: return "arrow.left.arrow.right"
        }
    }
}

enum RewriteMode: String, CaseIterable, Identifiable, Codable {
    case fixGrammar = "fix_grammar"
    case rephrase = "rephrase"
    case improveClarity = "improve_clarity"
    case concise = "concise"
    case professional = "professional"
    case casual = "casual"
    case academic = "academic"
    case translate = "translate"

    static let rewriteStyles: [RewriteMode] = [
        .rephrase, .improveClarity, .concise, .professional, .casual, .academic,
    ]

    var primaryTab: PrimaryTab {
        switch self {
        case .fixGrammar: return .fix
        case .translate: return .translate
        default: return .rewrite
        }
    }

    var id: String { rawValue }

    var label: String {
        switch self {
        case .fixGrammar: return "Fix Grammar"
        case .rephrase: return "Rephrase"
        case .improveClarity: return "Improve Clarity"
        case .concise: return "Make Concise"
        case .professional: return "Professional"
        case .casual: return "Casual"
        case .academic: return "Academic"
        case .translate: return "Translate (EN ⇄ DE)"
        }
    }

    var shortLabel: String {
        switch self {
        case .fixGrammar: return "Fix"
        case .rephrase: return "Rephrase"
        case .improveClarity: return "Clarity"
        case .concise: return "Concise"
        case .professional: return "Formal"
        case .casual: return "Casual"
        case .academic: return "Academic"
        case .translate: return "Translate"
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

struct StylePreset: Identifiable, Codable, Equatable {
    let id: String
    let name: String
    let mode: RewriteMode
    let language: LanguageCode
    let formality: FormalityLevel
    let isBuiltIn: Bool

    static let builtInDefaults: [StylePreset] = [
        StylePreset(
            id: "builtin-executive",
            name: "Executive Polish",
            mode: .professional,
            language: .auto,
            formality: .formal,
            isBuiltIn: true
        ),
        StylePreset(
            id: "builtin-message",
            name: "Quick Message",
            mode: .casual,
            language: .auto,
            formality: .informal,
            isBuiltIn: true
        ),
        StylePreset(
            id: "builtin-brief",
            name: "Brief & Direct",
            mode: .concise,
            language: .auto,
            formality: .auto,
            isBuiltIn: true
        ),
        StylePreset(
            id: "builtin-academic",
            name: "Academic Prose",
            mode: .academic,
            language: .auto,
            formality: .formal,
            isBuiltIn: true
        ),
    ]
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

struct AppProfile: Codable, Equatable {
    var appName: String? = nil
    var language: LanguageCode
    var formality: FormalityLevel
    var rewriteStyle: RewriteMode

    var summaryBadge: String {
        var parts: [String] = []
        if language != .auto { parts.append(language.rawValue.uppercased()) }
        if formality != .auto {
            parts.append(formality == .formal ? "Formal" : "Casual")
        } else if rewriteStyle != .rephrase {
            parts.append(rewriteStyle.shortLabel)
        }
        return parts.isEmpty ? "Auto" : parts.joined(separator: " · ")
    }
}

struct RewriteRequestPayload: Codable {
    let text: String
    let mode: String
    let language: String
    let formality: String
    let provider: String?
    let preserveFormatting: Bool
    let explain: Bool
    let instruction: String?
    let protectedTerms: [String]?

    enum CodingKeys: String, CodingKey {
        case text, mode, language, formality, provider, explain, instruction
        case preserveFormatting = "preserve_formatting"
        case protectedTerms = "protected_terms"
    }
}

struct RewriteResponsePayload: Codable {
    let requestId: String
    let mode: String
    let language: String
    let provider: String
    let fallbackFrom: String?
    let model: String
    let originalText: String
    let rewrittenText: String
    let changed: Bool
    let diffs: [DiffOp]
    let explanations: [String]?
    let latencyMs: Int

    enum CodingKeys: String, CodingKey {
        case mode, language, provider, model, changed, diffs, explanations
        case requestId = "request_id"
        case fallbackFrom = "fallback_from"
        case originalText = "original_text"
        case rewrittenText = "rewritten_text"
        case latencyMs = "latency_ms"
    }
}

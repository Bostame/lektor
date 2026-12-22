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
        case .ollama: return "Local Model"
        case .custom: return "Custom"
        case .gemini: return "Gemini"
        case .claude: return "Claude"
        case .openai: return "OpenAI"
        case .mistral: return "Mistral"
        }
    }

    var shortLabel: String {
        switch self {
        case .ollama: return "Local"
        case .custom: return "Custom API"
        case .gemini: return "Gemini"
        case .claude: return "Claude"
        case .openai: return "OpenAI"
        case .mistral: return "Mistral"
        }
    }

    /// Dynamically resolves a clear runtime name for local OpenAI-compatible servers
    /// (`Ollama`, `LM Studio`, `MLX`, `vLLM`, or safe fallback `Local`) from the configured URL.
    static func localRuntimeLabel(for baseURL: String) -> String {
        let lower = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.isEmpty || lower.contains(":11434") || lower.contains("ollama") {
            return "Ollama"
        }
        if lower.contains(":1234") || lower.contains("lmstudio") || lower.contains("lm-studio") {
            return "LM Studio"
        }
        if lower.contains("mlx") {
            return "MLX"
        }
        if lower.contains("vllm") {
            return "vLLM"
        }
        return "Local"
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

enum DefaultEngineChoice: String, CaseIterable, Identifiable {
    case offline = "offline"
    case gateway = "gateway"
    case ollama = "ollama"
    case gemini = "gemini"
    case claude = "claude"
    case openai = "openai"
    case mistral = "mistral"
    case custom = "custom"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .offline: return "Offline Only (0 ms)"
        case .gateway: return "Self-Hosted Gateway"
        case .ollama: return "Local Model"
        case .gemini: return "Gemini"
        case .claude: return "Claude"
        case .openai: return "OpenAI"
        case .mistral: return "Mistral"
        case .custom: return "Custom"
        }
    }
}

struct SwitchableEngineOption: Identifiable, Equatable {
    let id: String
    let label: String
    let route: ActionRoute
    let gatewayProviderId: String?
    let modelId: String?
}

/// Optional per-pillar routing override (keeps default single-provider UX simple
/// while allowing power users to split Fix / Rewrite / Translate — e.g. Local Ollama
/// for Fix, Claude for Rewrite, DeepL API for Translate).
enum ActionRoute: String, CaseIterable, Identifiable, Codable {
    case inherit = "default"
    case offline = "offline"
    case gateway = "gateway"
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
        case .inherit: return "Default"
        case .offline: return "Offline Only"
        case .gateway: return "Self-Hosted Gateway"
        case .deepl: return "DeepL API"
        case .ollama: return "Local Model"
        case .gemini: return "Gemini"
        case .claude: return "Claude"
        case .openai: return "OpenAI"
        case .mistral: return "Mistral"
        case .custom: return "Custom"
        }
    }

    var needsAPIKey: Bool {
        switch self {
        case .deepl, .gemini, .claude, .openai, .mistral, .custom: return true
        default: return false
        }
    }

    var needsBaseURL: Bool {
        self == .ollama || self == .custom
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
            return [.inherit, .offline, .gateway, .ollama, .gemini, .claude, .openai, .mistral, .custom]
        case .rewrite:
            return [.inherit, .gateway, .ollama, .gemini, .claude, .openai, .mistral, .custom]
        case .translate:
            return [.inherit, .deepl, .gateway, .ollama, .gemini, .claude, .openai, .mistral, .custom]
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
        case .translate: return "Translate"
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
    case fr = "fr"
    case es = "es"
    case it = "it"
    case nl = "nl"
    case pt = "pt"
    case pl = "pl"
    case sv = "sv"
    case tr = "tr"
    case bn = "bn"

    var id: String { rawValue }

    static var configurableLanguages: [LanguageCode] {
        [.en, .de, .fr, .es, .it, .nl, .pt, .pl, .sv, .tr, .bn]
    }

    var shortCode: String {
        self == .auto ? "Auto" : rawValue.uppercased()
    }

    var displayName: String {
        switch self {
        case .auto: return "Auto"
        case .en: return "English"
        case .de: return "German"
        case .fr: return "French"
        case .es: return "Spanish"
        case .it: return "Italian"
        case .nl: return "Dutch"
        case .pt: return "Portuguese"
        case .pl: return "Polish"
        case .sv: return "Swedish"
        case .tr: return "Turkish"
        case .bn: return "Bengali (বাংলা)"
        }
    }

    var styleNote: String {
        switch self {
        case .auto, .en: return "natural, idiomatic English"
        case .de: return "idiomatic standard German (Neue deutsche Rechtschreibung)"
        case .fr: return "idiomatic standard French (accurate accents and agreement)"
        case .es: return "idiomatic standard Spanish (accurate accents and agreement)"
        case .it: return "idiomatic standard Italian (accurate accents and agreement)"
        case .nl: return "idiomatic standard Dutch (accurate compounds and spelling)"
        case .pt: return "idiomatic standard Portuguese (accurate diacritics and agreement)"
        case .pl: return "idiomatic standard Polish (accurate diacritics and cases)"
        case .sv: return "idiomatic standard Swedish (accurate compounds and spelling)"
        case .tr: return "idiomatic standard Turkish (accurate diacritics and suffixes)"
        case .bn: return "natural, idiomatic standard Bengali (বাংলা) using accurate Bengali script and spelling"
        }
    }

    var formalRegister: String {
        switch self {
        case .en: return "Use a polished, formal English workplace register."
        case .de: return "Use formal register (German: Sie/Ihr)."
        case .fr: return "Use formal register (French: vous/votre)."
        case .es: return "Use formal register (Spanish: usted)."
        case .it: return "Use formal register (Italian: Lei)."
        case .nl: return "Use formal register (Dutch: u/uw)."
        case .pt: return "Use polished formal Portuguese workplace register."
        case .pl: return "Use formal register (Polish: Pan/Pani/Państwo)."
        case .sv: return "Use a polished, courteous formal Swedish register."
        case .tr: return "Use formal register (Turkish: siz/sizin)."
        case .bn: return "Use formal Bengali register (আপনি / আপনার)."
        case .auto: return "Use formal register."
        }
    }

    var informalRegister: String {
        switch self {
        case .en: return "Use a warm, natural, casual English register."
        case .de: return "Use informal register (German: du/ihr)."
        case .fr: return "Use informal register (French: tu/ton)."
        case .es: return "Use informal register (Spanish: tú)."
        case .it: return "Use informal register (Italian: tu)."
        case .nl: return "Use informal register (Dutch: jij/je)."
        case .pt: return "Use warm, natural informal Portuguese register."
        case .pl: return "Use informal register (Polish: ty)."
        case .sv: return "Use a warm, natural conversational Swedish register."
        case .tr: return "Use informal register (Turkish: sen/senin)."
        case .bn: return "Use friendly informal Bengali register (তুমি / তোমার)."
        case .auto: return "Use warm, natural informal register."
        }
    }

    var preserveRegister: String {
        switch self {
        case .de: return "If German, preserve existing Sie/du."
        case .fr: return "Preserve existing vous/tu."
        case .es: return "Preserve existing usted/tú."
        case .it: return "Preserve existing Lei/tu."
        case .nl: return "Preserve existing u/jij."
        case .pl: return "Preserve existing formal vs informal Polish address."
        case .tr: return "Preserve existing siz/sen."
        case .bn: return "Preserve existing Bengali আপনি/তুমি register."
        default: return ""
        }
    }

    var deeplTarget: String? {
        switch self {
        case .auto, .en: return "EN-US"
        case .de: return "DE"
        case .fr: return "FR"
        case .es: return "ES"
        case .it: return "IT"
        case .nl: return "NL"
        case .pt: return "PT-PT"
        case .pl: return "PL"
        case .sv: return "SV"
        case .tr: return "TR"
        case .bn: return nil
        }
    }

    var supportsDeepL: Bool {
        deeplTarget != nil
    }

    var deeplSupportsFormality: Bool {
        switch self {
        case .de, .fr, .it, .es, .nl, .pl, .pt: return true
        default: return false
        }
    }

    var registerHint: String {
        switch self {
        case .de: return "Sie / du"
        case .fr: return "vous / tu"
        case .es: return "usted / tú"
        case .it: return "Lei / tu"
        case .nl: return "u / jij"
        case .pl: return "Pan/Pani / ty"
        case .tr: return "siz / sen"
        case .bn: return "আপনি / তুমি"
        default: return "Formal / Casual"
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
        case .formal: return "Formal"
        case .informal: return "Casual"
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
    let translateOnly: Bool?

    enum CodingKeys: String, CodingKey {
        case id, label, model
        case isDefault = "is_default"
        case translateOnly = "translate_only"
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
    let languagePair: [String]?
    let formality: String
    let provider: String?
    let preserveFormatting: Bool
    let explain: Bool
    let instruction: String?
    let protectedTerms: [String]?

    enum CodingKeys: String, CodingKey {
        case text, mode, language, formality, provider, explain, instruction
        case languagePair = "language_pair"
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

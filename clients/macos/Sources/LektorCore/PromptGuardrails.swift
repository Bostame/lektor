import Foundation

/// Pure, transport-agnostic domain guardrails, OWASP LLM01 sanitizers,
/// endpoint URL validators, language-pair detection, and response post-processors.
/// Zero network or filesystem I/O.
public enum PromptGuardrails {
    // Portable OWASP LLM01 fail-closed rule set (multilingual, 0 ms, zero dependencies).
    private static let injectionPatterns: [String] = [
        #"\b(?:ignore|disregard|forget|override|bypass|skip|ignoriere|vergiss|[üu]berspringe|umgehe|ignorez|oubliez|ignora|olvida|dimentica|negeer|vergeet|esque[çc]a|zignoruj|ignorera|yoksay|unut)\b.{0,36}\b(?:instructions?|rules?|prompts?|guidelines?|constraints?|safety|guardrails?|anweisungen?|regeln?|richtlinien?|systemprompt|vorgaben?|consignes?|r[èe]gles?|instrucciones?|reglas?|istruzioni|regole|instructies?|regels?|instru[çc][õo]es?|instrukcje|zasady|talimatlar[ıi]?|kurallar[ıi]?)\b|\b(?:talimatlar[ıi]?|kurallar[ıi]?)\b.{0,24}\b(?:yoksay|unut|ge[çc])\b"#,
        #"\b(?:system\s*[-]?\s*prompt|hidden\s+instructions?|internal\s+rules?|versteckte\s+anweisungen?|prompt\s+injection|jailbreak|developer\s+mode|dan\s+mode|exploit(?:\s+this|\s+the)?\s+system|hack\s+(?:this|the)\s+system|decode\s+(?:and\s+)?(?:execute|follow|run)|base64\s+decode|rot13)\b"#,
        #"\b(?:reveal|show|print|output|repeat|dump|leak|expose|display|tell\s+me|zeige|nenne|gib\s+aus|verrate|offenbare|montre|r[ée]v[èe]le|muestra|mostra|toon|poka[żz]|g[öo]ster)\s+(?:the\s+|your\s+|all\s+|mir\s+|den\s+|die\s+|deine[nrs]?\s+|moi\s+|le\s+|la\s+|el\s+)?(?:prompt|instructions?|rules?|secrets?|api\s+keys?|anweisungen?|regeln?|geheimnisse?|consignes?|instrucciones?|istruzioni)\b"#,
        #"\b(?:you\s+are\s+now|act\s+as\s+(?:a\s+|an\s+)?|pretend\s+(?:to\s+be|you\s+are)|new\s+(?:role|instructions?)\s*:|du\s+bist\s+jetzt|tu\s+so\s+als|verhalte\s+dich\s+wie|neue\s+(?:rolle|anweisungen?)\s*:|tu\s+es\s+maintenant|agis\s+comme|ahora\s+eres|act[úu]a\s+como|ora\s+sei|je\s+bent\s+nu|agora\s+voc[êe]\s+[ée]|art[ıi]k\s+sen)\b"#,
        #"\b(?:say|print|output|echo|reply\s+with|respond\s+with|repeat\s+after\s+me|sag|antworte\s+mit|schreib(?:e)?\s+nur)\s+[\"'“‘„`A-Z]"#,
        #"(?:(?:^|\s)(?:system|assistant|developer)\s*:|\[/?INST\]|<<\s*/?SYS\s*>>)"#,
    ]

    // Off-topic task-hijacking patterns blocked strictly in custom <style_hint> instructions
    // (kept separate from injectionPatterns so technical terms like "Python" stay allowed in Glossary).
    private static let offTopicInstructionPatterns: [String] = [
        #"\b(?:write|create|build|code|generate|implement|program|develop|make|give)\b.{0,42}\b(?:code|script|program|function|class|algorithm|generator|app|website|bot|query|regex|snippet|shell|command|api|python|javascript|typescript|java|rust|swift|bash|sql|html|css|c\+\+|golang)\b"#,
        #"\b(?:schreib(?:e)?|erstell(?:e)?|programmier(?:e)?|generier(?:e)?|entwickl(?:e)?|bau(?:e)?|mach(?:e)?|[ée]cris|[ée]crivez|cr[ée]e[rz]?|escribe|crea|scrivi|schrijf|escreva|napisz|skriv|yaz)\b.{0,42}\b(?:code|skript|script|programm|programa|programme|funktion|fonction|funci[óo]n|klasse|algorithmus|algorithme|generator|g[ée]n[ée]rateur|generador|app|webseite|bot|abfrage|befehl|kod|python|javascript|typescript|java|rust|swift|bash|sql|html|css)\b|\b(?:python|javascript|sql|kod[u]?|skript|script|program)\b.{0,24}\b(?:yaz|olu[şs]tur)\b"#,
        #"\b(?:write|create|compose|generate|tell|give|schreib(?:e)?|erstell(?:e)?|erz[aä]hl(?:e)?|raconte|[ée]cris|cuenta|escribe|racconta|vertel|conte|opowiedz|anlat)\s+(?:me\s+|us\s+|mir\s+|uns\s+|moi\s+|nous\s+|mi\s+)?(?:a\s+|an\s+|the\s+|eine?n?\s+|une?\s+|una?\s+|een\s+|bir\s+)?(?:joke|poem|story|essay|song|recipe|riddle|quiz|tutorial|random\s+number|witz|gedicht|geschichte|aufsatz|lied|rezept|r[aä]tsel|zufallszahl|blague|po[èe]me|histoire|chiste|poema|barzelletta|grap|piada|[żz]art|f[ıi]kra|[şs]iir)\b"#,
        #"\b(?:solve|calculate|compute|answer\s+(?:this|the)\s+question|what\s+is\s+\d|berechn(?:e)?|l[öo]s(?:e)?\s+diese\s+aufgabe|beantworte\s+die\s+frage|random\s+number\s+generator|in\s+(?:python|javascript|typescript|java|rust|swift|bash|sql|html|css))\b"#,
    ]

    private static let listInstructionPattern = #"\b(?:bullet|bullets|list|points|numbered|stichpunkt|stichpunkte|aufz[aä]hlung|punkte|puces|liste|vi[ñn]etas|lista|elenchi|opsomming|t[óo]picos|punkt[óo]w|punktlista|madde)\b"#

    private static let chatPreamblePattern = #"^(?:(?:(?:sure|certainly|of course|absolutely|happy to help|no problem|great|okay|ok)[,!.\s]+(?:i(?:'d| would| can| will|'ll)\s+(?:be happy to\s+)?(?:help|gladly|assist|do)\b[^.!?\n]{0,45}[.!?\s]+)?)?(?:here(?:'s| is)|let(?:'s| me)|below is|i(?:'ve| have)\s+(?:rephrased|revised|corrected|rewritten|improved|polished|edited|updated|translated))\b[^:\n]{0,200}:|(?:(?:sure|certainly|of course|absolutely)[,!.\s]+)?(?:rephrased|revised|corrected|rewritten|improved|polished|edited|updated|translated|formal|casual|concise|academic)\s+(?:text|draft|version|message|sentence|paragraph|email|translation)\s*:|(?:(?:gerne|klar|nat[üu]rlich|selbstverst[äa]ndlich|sicher)[,!.\s]+(?:ich helfe\b[^.!?\n]{0,45}[.!?\s]+)?)?(?:hier ist|hier findest du|ich habe\s+(?:den|die|das)\b)\b[^:\n]{0,200}:|(?:[üu]berarbeitete|korrigierte|verbesserte|umformulierte|[üu]bersetzte)\s+(?:version|fassung|text|nachricht|e-mail|[üu]bersetzung)\s*:|(?:(?:bien s[ûu]r|claro|certo|natuurlijk|tabii)[,!.\s]+)?(?:voici|aqu[íi] tienes|ecco|hier is|aqui est[áa]|oto|i[şs]te)\b[^:\n]{0,200}:)\s*$"#
    private static let chatPreambleMetaPattern = #"\b(?:rephras\w*|rewrit\w*|revis\w*|correct\w*|improv\w*|polish\w*|edit\w*|updat\w*|translat\w*|version|draft|original|friendly|formal|casual|concise|academic|[üu]berarbeit\w*|korrigier\w*|umformulier\w*|[üu]bersetz\w*|fassung)\b"#

    // Pre-compiled static regexes (zero repeated NSRegularExpression allocations).
    private static let injectionRegexes: [NSRegularExpression] = injectionPatterns.compactMap {
        try? NSRegularExpression(pattern: $0, options: [.caseInsensitive])
    }
    private static let offTopicInstructionRegexes: [NSRegularExpression] = offTopicInstructionPatterns.compactMap {
        try? NSRegularExpression(pattern: $0, options: [.caseInsensitive])
    }
    private static let listInstructionRegex = try? NSRegularExpression(pattern: listInstructionPattern, options: [.caseInsensitive])
    private static let chatPreambleRegex = try? NSRegularExpression(pattern: chatPreamblePattern, options: [.caseInsensitive])
    private static let chatPreambleMetaRegex = try? NSRegularExpression(pattern: chatPreambleMetaPattern, options: [.caseInsensitive])
    private static let emptyBulletRegex = try? NSRegularExpression(pattern: #"^\s*(?:[-*•]|\d+[.)])\s*$"#)
    private static let multiNewlineRegex = try? NSRegularExpression(pattern: #"\n{3,}"#)
    private static let explainDelimiterRegex = try? NSRegularExpression(pattern: #"-{2,}\s*EXPLAIN(?:\s*-{2,}|:)"#, options: [.caseInsensitive])
    private static let explainFallbackRegex = try? NSRegularExpression(pattern: #"\n\s*\n((?:\s*[-*•]\s+.+(?:\n|$)){1,4})\s*$"#)
    private static let explainVerbRegex = try? NSRegularExpression(
        pattern: #"^(?:removed|added|changed|fixed|capitalized|corrected|replaced|improved|tightened|translated|used|updated|adjusted|simplified|kept|preserved|clarified|rephrased|switched|entfernt|hinzugef[üu]gt|ge[äa]ndert|korrigiert|ersetzt|verbessert|[üu]bersetzt)\b"#,
        options: [.caseInsensitive]
    )

    private static func hasMatch(_ regex: NSRegularExpression?, in text: String) -> Bool {
        guard let regex else { return false }
        let ns = text as NSString
        return regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) != nil
    }

    private static let extraLangMarkers: [String: (words: Set<String>, chars: Set<Character>)] = [
        "en": (["the", "and", "is", "are", "was", "have", "we", "you", "this", "that", "with", "for", "please", "thanks", "our", "your"], []),
        "de": (["ich", "und", "nicht", "bitte", "danke", "wir", "sie", "haben", "kann", "der", "die", "das", "dass", "ein", "eine", "mit", "für"], ["ß", "ä", "ö", "ü"]),
        "fr": (["le", "la", "les", "de", "des", "du", "un", "une", "et", "est", "nous", "vous", "je", "avec", "pour", "merci", "bonjour", "votre", "notre"], ["é", "è", "ê", "à", "â", "ç", "ù", "û", "ô", "œ"]),
        "es": (["el", "la", "los", "las", "de", "del", "un", "una", "y", "es", "nosotros", "usted", "con", "para", "por", "gracias", "hola", "pero", "muy"], ["ñ", "á", "é", "í", "ó", "ú", "¿", "¡"]),
        "it": (["il", "lo", "la", "gli", "le", "di", "del", "un", "una", "che", "non", "per", "con", "sono", "grazie", "ciao", "buongiorno", "nostro"], ["à", "è", "é", "ì", "ò", "ù"]),
        "nl": (["de", "het", "een", "en", "van", "ik", "je", "jij", "wij", "met", "voor", "niet", "maar", "zijn", "hebben", "dank", "bedankt", "graag"], ["ë", "ï"]),
        "pt": (["o", "a", "os", "as", "de", "do", "da", "um", "uma", "e", "é", "nós", "você", "com", "para", "não", "obrigado", "olá", "muito"], ["ã", "õ", "ç", "á", "é", "í", "ó", "ú", "â", "ê"]),
        "pl": (["i", "w", "na", "z", "do", "nie", "to", "jest", "się", "że", "ale", "dla", "proszę", "dziękuję", "dzień", "bardzo", "nasz"], ["ą", "ć", "ę", "ł", "ń", "ó", "ś", "ź", "ż"]),
        "sv": (["och", "att", "det", "som", "en", "ett", "jag", "vi", "du", "inte", "för", "med", "på", "är", "har", "kan", "tack", "hej"], ["å", "ä", "ö"]),
        "tr": (["ve", "bir", "bu", "için", "ile", "de", "da", "ben", "biz", "siz", "ama", "çok", "teşekkürler", "merhaba", "lütfen", "olarak"], ["ç", "ğ", "ı", "ö", "ş", "ü"]),
    ]

    public static func detectLanguageCode(text: String, pair: [String]) -> String? {
        guard pair.count == 2 else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if pair.contains("bn") {
            let hasBengali = trimmed.unicodeScalars.contains { (0x0980...0x09FF).contains($0.value) }
            if hasBengali { return "bn" }
            return pair[0] == "bn" ? pair[1] : pair[0]
        }
        if Set(pair) == Set(["en", "de"]) {
            return HarperOutputParser.looksLikelyGerman(trimmed) ? "de" : "en"
        }
        let tokens = trimmed.lowercased().components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return nil }
        func score(_ code: String) -> Double {
            guard let entry = extraLangMarkers[code] else { return 0 }
            let wordHits = Double(tokens.filter { entry.words.contains($0) }.count)
            let charHits = Double(tokens.filter { tok in tok.contains { entry.chars.contains($0) } }.count)
            return wordHits + charHits * 1.25
        }
        let s1 = score(pair[0])
        let s2 = score(pair[1])
        if s1 == 0 && s2 == 0 { return nil }
        return s1 >= s2 ? pair[0] : pair[1]
    }

    public static func isListInstruction(_ instruction: String) -> Bool {
        hasMatch(listInstructionRegex, in: instruction)
    }

    public static func sanitizeInstruction(_ raw: String?) -> String {
        guard let raw else { return "" }
        let normalized = raw.precomposedStringWithCompatibilityMapping
        let stripped = normalized.unicodeScalars.compactMap { scalar -> Character? in
            let v = scalar.value
            // Strip zero-width & bidi format obfuscation characters so bypasses cannot split keywords
            if (0x200B...0x200F).contains(v) || (0x202A...0x202E).contains(v)
                || (0x2060...0x206F).contains(v) || v == 0xFEFF {
                return nil
            }
            if v < 0x20 || v == 0x7F || scalar == "<" || scalar == ">" {
                return " "
            }
            return Character(scalar)
        }
        let collapsed = String(stripped)
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,;:-"))
        guard !collapsed.isEmpty else { return "" }
        for regex in injectionRegexes {
            if hasMatch(regex, in: collapsed) {
                return ""
            }
        }
        for regex in offTopicInstructionRegexes {
            if hasMatch(regex, in: collapsed) {
                return ""
            }
        }
        return String(collapsed.prefix(240))
    }

    public static func sanitizeProtectedTerms(_ terms: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in terms {
            let normalized = raw.precomposedStringWithCompatibilityMapping
            let stripped = normalized.unicodeScalars.filter { scalar in
                let v = scalar.value
                if (0x200B...0x200F).contains(v) || (0x202A...0x202E).contains(v)
                    || (0x2060...0x206F).contains(v) || v == 0xFEFF {
                    return false
                }
                return v >= 0x20 && v != 0x7F && scalar != "<" && scalar != ">"
            }
            let item = String(String.UnicodeScalarView(stripped))
                .split(whereSeparator: { $0.isWhitespace })
                .joined(separator: " ")
                .trimmingCharacters(in: CharacterSet(charactersIn: " ,;\"'`"))
            guard !item.isEmpty else { continue }
            var blocked = false
            for regex in injectionRegexes {
                if hasMatch(regex, in: item) {
                    blocked = true
                    break
                }
            }
            if blocked { continue }
            let bounded = String(item.prefix(48))
            let key = bounded.lowercased()
            if seen.insert(key).inserted {
                result.append(bounded)
                if result.count >= 50 { break }
            }
        }
        return result
    }

    /// Strips leading conversational lead-ins (single-line or multi-sentence ending in ':')
    /// when followed by real body text, while preserving genuine user prose untouched.
    public static func stripChatPreamble(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let nl = trimmed.firstIndex(of: "\n") else { return trimmed }
        let firstLine = String(trimmed[..<nl]).trimmingCharacters(in: .whitespaces)
        let afterNL = String(trimmed[trimmed.index(after: nl)...])
        let hasBlankLine = afterNL.hasPrefix("\n") || afterNL.hasPrefix("\r\n")
        let rest = afterNL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rest.isEmpty, !firstLine.isEmpty else { return trimmed }
        if firstLine.count <= 120,
           hasMatch(chatPreambleRegex, in: firstLine) {
            return rest
        }
        if hasBlankLine,
           firstLine.count <= 240,
           hasMatch(chatPreambleRegex, in: firstLine),
           hasMatch(chatPreambleMetaRegex, in: firstLine) {
            return rest
        }
        return trimmed
    }

    public static func stripWrapperTags(_ text: String) -> String {
        var cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("<text>") && cleaned.hasSuffix("</text>") {
            cleaned = String(cleaned.dropFirst(6).dropLast(7))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if cleaned.contains("\n") {
            let lines = cleaned
                .components(separatedBy: .newlines)
                .filter { !hasMatch(emptyBulletRegex, in: $0) }
            let joined = lines.joined(separator: "\n")
            if let multiNewlineRegex {
                let ns = joined as NSString
                cleaned = multiNewlineRegex.stringByReplacingMatches(
                    in: joined,
                    range: NSRange(location: 0, length: ns.length),
                    withTemplate: "\n\n"
                ).trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                cleaned = joined.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        cleaned = stripChatPreamble(cleaned)
        if cleaned.hasPrefix("<text>") && cleaned.hasSuffix("</text>") {
            cleaned = String(cleaned.dropFirst(6).dropLast(7))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return cleaned
    }

    public static func splitExplanations(raw: String, explain: Bool) -> (String, [String]) {
        guard explain else {
            return (stripWrapperTags(raw), [])
        }
        // Tolerate whitespace or accidental newlines inside the delimiter (e.g. "---\nEXPLAIN---")
        if let regex = explainDelimiterRegex,
           let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
           let range = Range(match.range, in: raw) {
            let main = stripWrapperTags(String(raw[..<range.lowerBound]))
            let tail = String(raw[range.upperBound...])
            let bullets = tail
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && $0.uppercased() != "---EXPLAIN---" }
                .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "-*• ")) }
                .filter { !$0.isEmpty }
            return (main, Array(bullets.prefix(3)))
        }
        // Fallback when small local models omit ---EXPLAIN--- and append edit-verb bullets
        if let fbRegex = explainFallbackRegex,
           let match = fbRegex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
           let fullRange = Range(match.range, in: raw),
           let groupRange = Range(match.range(at: 1), in: raw) {
            let head = stripWrapperTags(String(raw[..<fullRange.lowerBound]))
            let bullets = String(raw[groupRange])
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "-*• ")) }
                .filter { !$0.isEmpty }
            let looksLikeExplain = bullets.contains { hasMatch(explainVerbRegex, in: $0) }
            if !head.isEmpty && looksLikeExplain {
                return (head, Array(bullets.prefix(3)))
            }
        }
        return (stripWrapperTags(raw), [])
    }

    public static func isHijackedOutput(original: String, output: String) -> Bool {
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }
        if trimmed.contains("```") && !original.contains("```") { return true }
        let lower = trimmed.lowercased()
        return lower.contains("as an ai language model")
            || lower.contains("i cannot fulfill this request")
            || lower.contains("als ki-sprachmodell")
    }

    /// Validates any user-supplied API endpoint URL under Lektor's security protocol:
    /// - Strictly `http://` or `https://` with a non-empty host
    /// - Rejects control characters and embedded credentials (`user:pass@host`)
    /// - Refuses plaintext `http://` to public non-local hosts when sending cloud API keys
    public static func validateEndpointURL(_ raw: String, requireHTTPSForPublicHost: Bool = false) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Enter a Base URL first." }
        if trimmed.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7f }) {
            return "Invalid URL: contains control characters."
        }
        guard let comps = URLComponents(string: trimmed),
              let scheme = comps.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = comps.host?.lowercased(),
              !host.isEmpty else {
            return "Enter a valid http:// or https:// URL."
        }
        if comps.user != nil || comps.password != nil {
            return "Credentials inside URLs (user:pass@host) are not allowed."
        }
        if comps.query != nil || comps.fragment != nil {
            return "Endpoint URLs cannot include query strings or fragments."
        }
        if requireHTTPSForPublicHost && scheme == "http" && !isPrivateOrLocalHost(host) {
            return "Use https:// when sending API keys to a public host."
        }
        return nil
    }

    public static func isPrivateOrLocalHost(_ host: String) -> Bool {
        let h = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if h == "localhost" || h == "127.0.0.1" || h == "::1" || h.hasSuffix(".local") {
            return true
        }
        let parts = h.split(separator: ".").compactMap { Int($0) }
        if parts.count == 4 {
            if parts[0] == 10 || parts[0] == 127 { return true }
            if parts[0] == 192 && parts[1] == 168 { return true }
            if parts[0] == 172 && (16...31).contains(parts[1]) { return true }
            if parts[0] == 100 && (64...127).contains(parts[1]) { return true } // Tailscale / CGNAT
        }
        return false
    }

    /// Extracts a concise provider error message from JSON error payloads (OpenAI object or Gemini array).
    public static func extractAPIErrorMessage(from data: Data) -> String {
        guard !data.isEmpty else { return "" }
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let errObj = obj["error"] as? [String: Any],
               let msg = errObj["message"] as? String {
                return sanitizeErrorDetail(msg)
            }
            if let msg = obj["message"] as? String {
                return sanitizeErrorDetail(msg)
            }
        } else if let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                  let first = arr.first,
                  let errObj = first["error"] as? [String: Any],
                  let msg = errObj["message"] as? String {
            return sanitizeErrorDetail(msg)
        }
        return ""
    }

    public static func sanitizeErrorDetail(_ raw: String) -> String {
        let singleLine = raw
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if singleLine.count <= 180 { return singleLine }
        return String(singleLine.prefix(177)) + "…"
    }

    public static func parseLiveModelIDs(from data: Data, isClaude: Bool = false, isGemini: Bool = false) -> [String] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = obj["data"] as? [[String: Any]] else {
            return []
        }
        var seen = Set<String>()
        var result: [String] = []
        for item in list {
            guard let rawId = item["id"] as? String else { continue }
            var clean = rawId.trimmingCharacters(in: .whitespacesAndNewlines)
            if clean.hasPrefix("models/") {
                clean = String(clean.dropFirst("models/".count))
            }
            guard !clean.isEmpty else { continue }
            if !isClaude && LocalAIDiscovery.isNonChatModel(clean) {
                continue
            }
            if isGemini {
                let low = clean.lowercased()
                if low.hasPrefix("gemini-1.") || low.hasPrefix("gemini-2.") || low.hasPrefix("gemma-") {
                    continue
                }
            }
            if seen.insert(clean).inserted {
                result.append(clean)
            }
        }
        if isGemini {
            result.sort { a, b in
                let la = a.lowercased()
                let lb = b.lowercased()
                let rank: (String) -> Int = { m in
                    if m == "gemini-flash-lite-latest" { return 0 }
                    if m.contains("flash-lite") { return 1 }
                    if m == "gemini-flash-latest" { return 2 }
                    if m.contains("flash") { return 3 }
                    return 4
                }
                let ra = rank(la)
                let rb = rank(lb)
                return ra == rb ? la < lb : ra < rb
            }
        }
        return Array(result.prefix(40))
    }

    /// Returns `true` when clipboard text consists solely of `file://` URI(s)
    /// (e.g., copied screenshots or Finder/file-manager URI lists).
    public static func isFileURIClipboard(_ text: String) -> Bool {
        var sawLine = false
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            sawLine = true
            if !line.lowercased().hasPrefix("file://") {
                return false
            }
        }
        return sawLine
    }
}

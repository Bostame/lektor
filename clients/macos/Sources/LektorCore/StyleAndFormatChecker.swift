import Foundation

public enum LocalHintKind: String, Equatable, Sendable {
    case spelling
    case grammar
    case format
}

public struct LocalHint: Identifiable, Equatable, Sendable {
    public let id: String
    public let range: NSRange
    public let original: String
    public let suggestion: String
    public let kind: LocalHintKind
    public let reason: String
    public let isAutoFixable: Bool

    public init(
        id: String,
        range: NSRange,
        original: String,
        suggestion: String,
        kind: LocalHintKind,
        reason: String,
        isAutoFixable: Bool = true
    ) {
        self.id = id
        self.range = range
        self.original = original
        self.suggestion = suggestion
        self.kind = kind
        self.reason = reason
        self.isAutoFixable = isAutoFixable
    }
}

/// Pure, deterministic, 0ms local grammar & formatting hygiene engine (EN + DE).
/// Zero AppKit / network dependencies — fully unit-tested in LektorCoreTests.
public enum StyleAndFormatChecker {
    private static let silentHPrefixes = ["hour", "honest", "honor", "honour", "heir"]
    private static let hardUPrefixes = ["uni", "use", "usu", "eur", "one", "once", "ubiq", "util", "uk"]

    private static func compileRegex(_ pattern: String, options: NSRegularExpression.Options = []) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern, options: options)
    }

    // Pre-compiled static regexes (zero per-keystroke NSRegularExpression allocations).
    private static let repeatedWordRegex = compileRegex(#"\b([A-Za-zÄÖÜäöüß]+)\s+\1\b"#, options: [.caseInsensitive])
    private static let multipleSpacesRegex = compileRegex(#"(?<=\S)[ ]{2,}(?=\S)"#)
    private static let spaceBeforePunctRegex = compileRegex(#"[ ]+(?=[,.;:!?])"#)
    private static let missingSpaceAfterPunctRegex = compileRegex(#"([,;!?])([A-Za-zÄÖÜäöüß])|([.])([A-ZÄÖÜ][a-zäöüß])"#)
    private static let sentenceCapRegex = compileRegex(#"(?:^\s*|[A-Za-zÄÖÜäöüß]{2,}[.!?]\s+)([a-zäöü])"#)
    private static let englishArticlesRegex = compileRegex(#"\b(a|an|A|An)\s+([A-Za-z]+)\b"#)

    private static let englishStyleRules: [(regex: NSRegularExpression, replacement: String, reason: String)] = [
        (#"\bcould of\b"#, "could have", "Use 'could have' instead of 'could of'"),
        (#"\bwould of\b"#, "would have", "Use 'would have' instead of 'would of'"),
        (#"\bshould of\b"#, "should have", "Use 'should have' instead of 'should of'"),
        (#"\balot\b"#, "a lot", "Write 'a lot' as two words"),
        (#"\bdiscuss about\b"#, "discuss", "Remove redundant 'about' after 'discuss'"),
        (#"\breturn back\b"#, "return", "Remove redundant 'back' after 'return'"),
        (#"\bin order to\b"#, "to", "Tighter phrasing: use 'to'"),
    ].compactMap { pattern, replacement, reason in
        guard let regex = compileRegex(pattern, options: [.caseInsensitive]) else { return nil }
        return (regex, replacement, reason)
    }

    private static let germanTypographyRules: [(regex: NSRegularExpression, replacement: String, kind: LocalHintKind, reason: String)] = [
        (#"\bz\.B\."#, "z. B.", .format, "Duden spacing: 'z. B.'"),
        (#"\bd\.h\."#, "d. h.", .format, "Duden spacing: 'd. h.'"),
        (#"\bu\.a\."#, "u. a.", .format, "Duden spacing: 'u. a.'"),
        (#"\bein bischen\b"#, "ein bisschen", .grammar, "Rechtschreibung: 'ein bisschen'"),
        (#"\bim vorraus\b"#, "im Voraus", .grammar, "Rechtschreibung: 'im Voraus'"),
    ].compactMap { pattern, replacement, kind, reason in
        guard let regex = compileRegex(pattern, options: [.caseInsensitive]) else { return nil }
        return (regex, replacement, kind, reason)
    }

    public static func check(text: String, languageCode: String = "auto") -> [LocalHint] {
        guard !text.isEmpty else { return [] }
        var hints: [LocalHint] = []

        hints.append(contentsOf: checkIndentationAndTrailingWhitespace(text))
        hints.append(contentsOf: checkRepeatedWords(text))
        hints.append(contentsOf: checkMultipleSpaces(text))
        hints.append(contentsOf: checkSpaceBeforePunctuation(text))
        hints.append(contentsOf: checkMissingSpaceAfterPunctuation(text))
        hints.append(contentsOf: checkSentenceCapitalization(text))
        if languageCode == "de" || languageCode == "auto" {
            hints.append(contentsOf: checkGermanTypographyAndCommonErrors(text))
        }

        if languageCode == "en" || languageCode == "auto" {
            hints.append(contentsOf: checkEnglishArticles(text))
            hints.append(contentsOf: checkEnglishGrammarAndStyle(text))
        }

        return deduplicateNonOverlapping(hints)
    }

    /// Safely replaces a single hint range.
    public static func apply(hint: LocalHint, to text: String) -> String {
        guard hint.isAutoFixable else { return text }
        let nsText = text as NSString
        guard hint.range.location != NSNotFound,
              hint.range.location + hint.range.length <= nsText.length else {
            return text
        }
        return nsText.replacingCharacters(in: hint.range, with: hint.suggestion)
    }

    /// Applies all non-overlapping auto-fixable hints right-to-left so ranges never shift.
    public static func applyAllAutoFixes(to text: String, hints: [LocalHint]) -> String {
        let fixable = deduplicateNonOverlapping(hints.filter { $0.isAutoFixable })
            .sorted { $0.range.location > $1.range.location }

        var mutable = text as NSString
        for hint in fixable {
            if hint.range.location != NSNotFound,
               hint.range.location + hint.range.length <= mutable.length {
                mutable = mutable.replacingCharacters(in: hint.range, with: hint.suggestion) as NSString
            }
        }
        return mutable as String
    }

    // MARK: - Deterministic Rules

    private static func checkIndentationAndTrailingWhitespace(_ text: String) -> [LocalHint] {
        var hints: [LocalHint] = []
        let nsText = text as NSString
        var offset = 0

        text.enumerateLines { line, _ in
            let lineLen = (line as NSString).length
            let trimmedLead = line.drop(while: { $0 == " " || $0 == "\t" })
            let leadCount = line.count - trimmedLead.count

            // Flag stray leading spaces on plain prose lines (preserve markdown bullets/code/quotes).
            let isStructuredLine = trimmedLead.hasPrefix("-")
                || trimmedLead.hasPrefix("*")
                || trimmedLead.hasPrefix(">")
                || trimmedLead.hasPrefix("#")
                || trimmedLead.hasPrefix("```")
                || trimmedLead.first?.isNumber == true

            if leadCount > 0 && !trimmedLead.isEmpty && !isStructuredLine {
                let leadRange = NSRange(location: offset, length: leadCount)
                hints.append(
                    LocalHint(
                        id: "indent:\(offset):\(leadCount)",
                        range: leadRange,
                        original: "↹ indent",
                        suggestion: "",
                        kind: .format,
                        reason: "Stray leading indentation"
                    )
                )
            }

            // Flag trailing spaces at end of line.
            let trimmedTail = line.reversed().drop(while: { $0 == " " || $0 == "\t" })
            let trailCount = line.count - trimmedTail.count
            if trailCount > 0 && !trimmedLead.isEmpty {
                let trailRange = NSRange(location: offset + lineLen - trailCount, length: trailCount)
                hints.append(
                    LocalHint(
                        id: "trail:\(trailRange.location):\(trailCount)",
                        range: trailRange,
                        original: "␣ trailing",
                        suggestion: "",
                        kind: .format,
                        reason: "Trailing whitespace"
                    )
                )
            }

            // Advance past line + newline separator (\r\n or \n)
            offset += lineLen
            if offset < nsText.length {
                let ch = nsText.character(at: offset)
                if ch == 13 && offset + 1 < nsText.length && nsText.character(at: offset + 1) == 10 {
                    offset += 2
                } else if ch == 10 || ch == 13 {
                    offset += 1
                }
            }
        }
        return hints
    }

    private static func checkRepeatedWords(_ text: String) -> [LocalHint] {
        regexMatches(regex: repeatedWordRegex, in: text).map { match, nsText in
            let full = nsText.substring(with: match.range)
            let first = nsText.substring(with: match.range(at: 1))
            return LocalHint(
                id: "repeat:\(match.range.location):\(full)",
                range: match.range,
                original: full,
                suggestion: first,
                kind: .grammar,
                reason: "Repeated word"
            )
        }
    }

    private static func checkMultipleSpaces(_ text: String) -> [LocalHint] {
        // Only flag multiple spaces between non-whitespace characters (not leading indentation).
        regexMatches(regex: multipleSpacesRegex, in: text).map { match, _ in
            LocalHint(
                id: "spaces:\(match.range.location):\(match.range.length)",
                range: match.range,
                original: "␣␣",
                suggestion: " ",
                kind: .format,
                reason: "Extra spaces"
            )
        }
    }

    private static func checkSpaceBeforePunctuation(_ text: String) -> [LocalHint] {
        regexMatches(regex: spaceBeforePunctRegex, in: text).map { match, _ in
            LocalHint(
                id: "spacepunct:\(match.range.location):\(match.range.length)",
                range: match.range,
                original: "␣ before punct",
                suggestion: "",
                kind: .format,
                reason: "Extra space before punctuation"
            )
        }
    }

    private static func checkMissingSpaceAfterPunctuation(_ text: String) -> [LocalHint] {
        // Match sentence punctuation followed directly by a capital letter (avoids URLs & decimals).
        regexMatches(regex: missingSpaceAfterPunctRegex, in: text).compactMap { match, nsText in
            let full = nsText.substring(with: match.range)
            if match.range(at: 1).location != NSNotFound {
                let p = nsText.substring(with: match.range(at: 1))
                let next = nsText.substring(with: match.range(at: 2))
                return LocalHint(
                    id: "missingspace:\(match.range.location):\(full)",
                    range: match.range,
                    original: full,
                    suggestion: "\(p) \(next)",
                    kind: .format,
                    reason: "Missing space after '\(p)'"
                )
            } else if match.range(at: 3).location != NSNotFound {
                let p = nsText.substring(with: match.range(at: 3))
                let next = nsText.substring(with: match.range(at: 4))
                return LocalHint(
                    id: "missingspace:\(match.range.location):\(full)",
                    range: match.range,
                    original: full,
                    suggestion: "\(p) \(next)",
                    kind: .format,
                    reason: "Missing space after '.'"
                )
            }
            return nil
        }
    }

    private static func checkSentenceCapitalization(_ text: String) -> [LocalHint] {
        // Flag lowercase letter at start of text or after real sentence end (skip single-letter abbr like z.B. / d.h. / e.g.)
        regexMatches(regex: sentenceCapRegex, in: text).compactMap { match, nsText in
            let letterRange = match.range(at: 1)
            guard letterRange.location != NSNotFound else { return nil }
            let ch = nsText.substring(with: letterRange)
            let upper = ch.uppercased()
            guard ch != upper else { return nil }
            return LocalHint(
                id: "cap:\(letterRange.location):\(ch)",
                range: letterRange,
                original: ch,
                suggestion: upper,
                kind: .grammar,
                reason: "Capitalize sentence start"
            )
        }
    }

    private static func checkEnglishArticles(_ text: String) -> [LocalHint] {
        regexMatches(regex: englishArticlesRegex, in: text).compactMap { match, nsText in
            let articleRange = match.range(at: 1)
            let article = nsText.substring(with: articleRange)
            let nextWord = nsText.substring(with: match.range(at: 2))
            let lowerNext = nextWord.lowercased()
            guard lowerNext.count >= 2 else { return nil }

            let needsAn = startsWithVowelSound(lowerNext)
            let isCurrentlyAn = article.lowercased() == "an"
            guard needsAn != isCurrentlyAn else { return nil }

            let isCapitalized = article.first?.isUppercase == true
            let replacement = needsAn ? (isCapitalized ? "An" : "an") : (isCapitalized ? "A" : "a")

            return LocalHint(
                id: "article:\(match.range.location):\(article)->\(replacement)",
                range: match.range,
                original: "\(article) \(nextWord)",
                suggestion: "\(replacement) \(nextWord)",
                kind: .grammar,
                reason: "Use '\(replacement)' before '\(nextWord)'"
            )
        }
    }

    private static func checkEnglishGrammarAndStyle(_ text: String) -> [LocalHint] {
        var hints: [LocalHint] = []
        for rule in englishStyleRules {
            for (match, nsText) in regexMatches(regex: rule.regex, in: text) {
                let orig = nsText.substring(with: match.range)
                let rep = preserveCase(template: orig, replacement: rule.replacement)
                hints.append(
                    LocalHint(
                        id: "enrule:\(match.range.location):\(orig)",
                        range: match.range,
                        original: orig,
                        suggestion: rep,
                        kind: .grammar,
                        reason: rule.reason
                    )
                )
            }
        }
        return hints
    }

    private static func checkGermanTypographyAndCommonErrors(_ text: String) -> [LocalHint] {
        // Duden / DIN 5008 standard German spacing & frequent writing traps (0 ms)
        var hints: [LocalHint] = []
        for rule in germanTypographyRules {
            for (match, nsText) in regexMatches(regex: rule.regex, in: text) {
                let orig = nsText.substring(with: match.range)
                hints.append(
                    LocalHint(
                        id: "derule:\(match.range.location):\(orig)",
                        range: match.range,
                        original: orig,
                        suggestion: rule.replacement,
                        kind: rule.kind,
                        reason: rule.reason
                    )
                )
            }
        }
        return hints
    }

    private static func preserveCase(template: String, replacement: String) -> String {
        guard let first = template.first, first.isUppercase, let repFirst = replacement.first else {
            return replacement
        }
        return repFirst.uppercased() + replacement.dropFirst()
    }

    private static func startsWithVowelSound(_ lowerWord: String) -> Bool {
        if silentHPrefixes.contains(where: { lowerWord.hasPrefix($0) }) {
            return true
        }
        if hardUPrefixes.contains(where: { lowerWord.hasPrefix($0) }) {
            return false
        }
        guard let first = lowerWord.first else { return false }
        return "aeiou".contains(first)
    }

    private static func regexMatches(
        regex: NSRegularExpression?,
        in text: String
    ) -> [(NSTextCheckingResult, NSString)] {
        guard let regex else { return [] }
        let nsText = text as NSString
        let range = NSRange(location: 0, length: nsText.length)
        return regex.matches(in: text, options: [], range: range).map { ($0, nsText) }
    }

    public static func deduplicateNonOverlapping(_ hints: [LocalHint]) -> [LocalHint] {
        let sorted = hints.sorted {
            if $0.range.location != $1.range.location {
                return $0.range.location < $1.range.location
            }
            if $0.isAutoFixable != $1.isAutoFixable {
                return $0.isAutoFixable && !$1.isAutoFixable
            }
            return $0.range.length > $1.range.length
        }
        var kept: [LocalHint] = []
        var lastEnd = -1
        for hint in sorted {
            if hint.range.location >= lastEnd {
                kept.append(hint)
                lastEnd = hint.range.location + hint.range.length
            } else if hint.isAutoFixable, let prev = kept.last, !prev.isAutoFixable {
                // Upgrade an overlapping non-fixable advisory to an auto-fixable hint
                kept[kept.count - 1] = hint
                lastEnd = hint.range.location + hint.range.length
            }
        }
        return kept
    }
}

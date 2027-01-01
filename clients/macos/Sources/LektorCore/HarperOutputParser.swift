import Foundation

/// Pure parser & merger for structured `harper-cli lint --format json` output.
/// Zero filesystem or process I/O — fully unit-tested in `LektorCoreTests`.
public enum HarperOutputParser {
    private struct FileReport: Decodable {
        let lints: [LintItem]
    }

    private struct LintItem: Decodable {
        let rule: String?
        let kind: String?
        let span: LintSpan
        let message: String
        let suggestions: [String]?
        let matchedText: String?

        enum CodingKeys: String, CodingKey {
            case rule, kind, span, message, suggestions
            case matchedText = "matched_text"
        }
    }

    private struct LintSpan: Decodable {
        let charStart: Int
        let charEnd: Int

        enum CodingKeys: String, CodingKey {
            case charStart = "char_start"
            case charEnd = "char_end"
        }
    }

    private static let germanUmlauts = CharacterSet(charactersIn: "ßäöüÄÖÜ")
    private static let quotedSpanRegex = try? NSRegularExpression(pattern: #"["“„«][^"”«»\n]{2,160}["”»]"#)
    private static let germanMarkers: Set<String> = [
        "ich", "mich", "mir", "dich", "dir", "du", "ihr", "ihm", "ihn", "uns", "euch",
        "und", "nicht", "bitte", "danke", "wir", "sie", "haben", "habe", "hast", "bin", "bist", "waren",
        "kann", "können", "werden", "würde", "muss", "soll", "sehr", "auch", "noch", "schon",
        "oder", "aber", "weil", "wenn", "mit", "auf", "aus", "bei", "nach", "von", "zum", "zur", "seit",
        "ist", "sind", "der", "die", "das", "dass", "den", "dem", "des",
        "ein", "eine", "einen", "einem", "einer", "es", "hier", "im", "am", "zu",
        "für", "über", "diese", "dieser", "dieses", "mein", "meine", "unser", "unsere",
        "gestern", "heute", "morgen", "leider", "gut", "gerne", "gern", "jetzt", "immer",
        "etwas", "nichts", "alles", "viel", "viele", "komplett", "geht", "komme", "kommt",
        "machen", "macht", "gemacht", "brauchen", "wieder", "zwischen", "sowie",
    ]
    private static let englishMarkers: Set<String> = [
        "the", "and", "is", "are", "was", "were", "have", "has", "had", "we", "you",
        "they", "this", "that", "these", "those", "with", "from", "for", "not", "can",
        "could", "would", "should", "will", "need", "please", "thanks", "thank", "our",
        "your", "their", "about", "again", "new", "here", "there", "what", "when",
        "where", "which", "who", "how", "but", "because",
    ]

    /// Lightweight heuristic that resists quoted titles and foreign proper nouns
    /// (e.g., an English email mentioning "München" or a quoted German event title stays EN).
    public static func looksLikelyGerman(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        let withoutQuotes: String = {
            if let regex = quotedSpanRegex {
                let ns = trimmed as NSString
                return regex.stringByReplacingMatches(
                    in: trimmed,
                    range: NSRange(location: 0, length: ns.length),
                    withTemplate: " "
                )
            }
            return trimmed
        }()
        let unquotedTokens = withoutQuotes.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        let sample = unquotedTokens.count >= 4 ? withoutQuotes : trimmed
        let tokens = sample.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        guard !tokens.isEmpty else {
            return sample.rangeOfCharacter(from: germanUmlauts) != nil
        }

        var deHits = 0
        var enHits = 0
        var umlautTokens = 0
        for tok in tokens {
            if germanMarkers.contains(tok) { deHits += 1 }
            if englishMarkers.contains(tok) { enHits += 1 }
            if tok.rangeOfCharacter(from: germanUmlauts) != nil { umlautTokens += 1 }
        }
        if enHits >= 2 && enHits > deHits + umlautTokens { return false }
        if umlautTokens > 0 && enHits == 0 { return true }
        if umlautTokens > 0 && deHits >= 1 && (deHits + umlautTokens) > enHits { return true }
        return deHits >= 2 && deHits > enHits && Double(deHits) / Double(tokens.count) >= 0.16
    }

    /// Parses `harper-cli lint --format json` output into exact UTF-16 `NSRange` hints.
    public static func parse(
        jsonData: Data,
        sourceText: String,
        ignoredWords: Set<String> = [],
        maxHints: Int = 12
    ) -> [LocalHint] {
        guard let reports = try? JSONDecoder().decode([FileReport].self, from: jsonData) else {
            return []
        }

        let scalars = Array(sourceText.unicodeScalars)
        // Precompute UTF-16 offset for every Unicode scalar index (O(n)) so emojis/umlauts align perfectly.
        var utf16Offsets = [Int](repeating: 0, count: scalars.count + 1)
        var running = 0
        for idx in 0..<scalars.count {
            utf16Offsets[idx] = running
            running += scalars[idx].utf16.count
        }
        utf16Offsets[scalars.count] = running

        let nsText = sourceText as NSString
        var results: [LocalHint] = []

        for report in reports {
            for (idx, lint) in report.lints.enumerated() {
                if results.count >= maxHints { break }
                let start = lint.span.charStart
                let end = lint.span.charEnd
                guard start >= 0, end > start, end <= scalars.count else { continue }

                let utf16Start = utf16Offsets[start]
                let utf16End = utf16Offsets[end]
                let nsRange = NSRange(location: utf16Start, length: utf16End - utf16Start)
                guard nsRange.location + nsRange.length <= nsText.length else { continue }

                let original = nsText.substring(with: nsRange)
                let lowered = original.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if ignoredWords.contains(lowered) { continue }

                let rawKind = lint.kind?.lowercased() ?? ""
                let kind: LocalHintKind = {
                    if rawKind == "spelling" { return .spelling }
                    if rawKind == "formatting" || lint.rule?.lowercased() == "spaces" { return .format }
                    return .grammar
                }()
                let extracted = extractSuggestion(
                    from: lint.suggestions ?? [],
                    matchedText: original
                )

                results.append(
                    LocalHint(
                        id: "harper:\(lint.rule ?? "rule"):\(nsRange.location):\(nsRange.length):\(idx)",
                        range: nsRange,
                        original: original,
                        suggestion: extracted.replacement ?? "",
                        kind: kind,
                        reason: lint.message,
                        isAutoFixable: extracted.isAutoFixable
                    )
                )
            }
        }
        return StyleAndFormatChecker.deduplicateNonOverlapping(results)
    }

    /// Merges base `0ms` hints with deeper grammar hints (Harper / LanguageTool).
    /// Auto-fixable deep hints upgrade/replace overlapping non-fixable macOS advisory hints
    /// so `Fix All` actually fixes every detectable error.
    public static func mergeHints(base: [LocalHint], deep: [LocalHint]) -> [LocalHint] {
        guard !deep.isEmpty else { return base }

        func rangesOverlap(_ a: NSRange, _ b: NSRange) -> Bool {
            let aStart = a.location
            let aEnd = aStart + max(a.length, 1)
            let bStart = b.location
            let bEnd = bStart + max(b.length, 1)
            return aStart < bEnd && bStart < aEnd
        }

        var merged = base
        for candidate in deep {
            let overlapping = merged.filter { rangesOverlap($0.range, candidate.range) }
            if overlapping.isEmpty {
                merged.append(candidate)
            } else if candidate.isAutoFixable && overlapping.allSatisfy({ !$0.isAutoFixable }) {
                // Upgrade non-fixable advisory hint(s) to this auto-fixable deep grammar hint
                merged.removeAll { rangesOverlap($0.range, candidate.range) }
                merged.append(candidate)
            }
        }
        return StyleAndFormatChecker.deduplicateNonOverlapping(merged)
    }

    private static func extractSuggestion(
        from suggestions: [String],
        matchedText: String
    ) -> (replacement: String?, isAutoFixable: Bool) {
        guard let first = suggestions.first?.trimmingCharacters(in: .whitespacesAndNewlines),
              !first.isEmpty else {
            return (nil, false)
        }

        // Format 1: Replace with: “grammar” or Replace with: "grammar"
        if first.lowercased().hasPrefix("replace with:") {
            var value = String(first.dropFirst("replace with:".count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            value = stripQuotes(value)
            if !value.isEmpty && value != matchedText {
                return (value, true)
            }
        }

        // Format 2: Remove / Remove error
        if first.lowercased().hasPrefix("remove") {
            return ("", true)
        }

        // Format 3: Insert “...”
        if first.lowercased().hasPrefix("insert ") {
            let inserted = stripQuotes(
                String(first.dropFirst("insert ".count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            )
            if !inserted.isEmpty {
                return (matchedText + inserted, true)
            }
        }

        return (nil, false)
    }

    private static func stripQuotes(_ text: String) -> String {
        if text.count >= 2 {
            let pairs: [(Character, Character)] = [("“", "”"), ("\"", "\""), ("'", "'"), ("`", "`")]
            for (open, close) in pairs {
                if text.first == open && text.last == close {
                    return String(text.dropFirst().dropLast())
                }
            }
        }
        return text
    }
}

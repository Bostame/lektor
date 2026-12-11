import AppKit
import Foundation
import LektorCore

enum LocalChecker {
    /// Combines macOS native NSSpellChecker (spelling + basic grammar) with
    /// LektorCore's deterministic StyleAndFormatChecker (indentation, spacing,
    /// punctuation, capitalization, repeated words, and English articles) in <5ms.
    @MainActor
    static func check(
        text: String,
        language: LanguageCode,
        ignoredWords: Set<String> = []
    ) -> [LocalHint] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return [] }

        var combined = StyleAndFormatChecker.check(text: text, languageCode: language.rawValue)

        let checker = NSSpellChecker.shared
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)

        let langCode: String? = {
            switch language {
            case .en: return "en"
            case .de: return "de"
            case .auto: return nil
            }
        }()

        let options: [NSSpellChecker.OptionKey: Any]? = langCode.map {
            let orthography = NSOrthography.defaultOrthography(forLanguage: $0)
            return [.orthography: orthography]
        }

        let results = checker.check(
            text,
            range: fullRange,
            types: NSTextCheckingResult.CheckingType.spelling.rawValue
                | NSTextCheckingResult.CheckingType.grammar.rawValue,
            options: options,
            inSpellDocumentWithTag: 0,
            orthography: nil,
            wordCount: nil
        )

        for match in results {
            guard match.range.location != NSNotFound,
                  match.range.location + match.range.length <= nsText.length else {
                continue
            }

            let original = nsText.substring(with: match.range)
            if original.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                continue
            }

            if match.resultType == NSTextCheckingResult.CheckingType.spelling {
                if ignoredWords.contains(original.lowercased()) {
                    continue
                }
                let guesses = checker.guesses(
                    forWordRange: match.range,
                    in: text,
                    language: langCode,
                    inSpellDocumentWithTag: 0
                )
                if let top = guesses?.first, top != original {
                    combined.append(
                        LocalHint(
                            id: "spell:\(match.range.location):\(original):\(top)",
                            range: match.range,
                            original: original,
                            suggestion: top,
                            kind: .spelling,
                            reason: "Spelling"
                        )
                    )
                }
            } else if match.resultType == NSTextCheckingResult.CheckingType.grammar,
                      let details = match.grammarDetails {
                for detail in details {
                    guard let desc = detail[NSGrammarUserDescription] as? String, !desc.isEmpty else {
                        continue
                    }
                    // Extract the exact offending phrase using NSGrammarRange (relative to match.range)
                    // instead of displaying the entire sentence!
                    var phraseRange = match.range
                    if let subRangeVal = detail[NSGrammarRange] as? NSValue {
                        let sub = subRangeVal.rangeValue
                        let absLoc = match.range.location + sub.location
                        if sub.location != NSNotFound, absLoc + sub.length <= nsText.length {
                            phraseRange = NSRange(location: absLoc, length: sub.length)
                        }
                    }
                    let rawPhrase = nsText.substring(with: phraseRange)
                    let corrections = (detail["NSGrammarCorrections"] as? [String])?
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty && $0 != rawPhrase }
                    if let fix = corrections?.first {
                        combined.append(
                            LocalHint(
                                id: "macgrammar-fix:\(phraseRange.location):\(rawPhrase):\(fix)",
                                range: phraseRange,
                                original: rawPhrase,
                                suggestion: fix,
                                kind: .grammar,
                                reason: desc,
                                isAutoFixable: true
                            )
                        )
                    } else {
                        var phrase = rawPhrase.trimmingCharacters(in: .whitespacesAndNewlines)
                        if phrase.count > 28 {
                            phrase = String(phrase.prefix(25)) + "…"
                        }
                        combined.append(
                            LocalHint(
                                id: "macgrammar:\(phraseRange.location):\(phrase):\(desc)",
                                range: phraseRange,
                                original: phrase,
                                suggestion: desc,
                                kind: .grammar,
                                reason: desc,
                                isAutoFixable: false
                            )
                        )
                    }
                }
            }
        }

        return Array(StyleAndFormatChecker.deduplicateNonOverlapping(combined).prefix(8))
    }

    static func apply(hint: LocalHint, to text: String) -> String {
        StyleAndFormatChecker.apply(hint: hint, to: text)
    }

    static func applyAllAutoFixes(to text: String, hints: [LocalHint]) -> String {
        StyleAndFormatChecker.applyAllAutoFixes(to: text, hints: hints)
    }
}

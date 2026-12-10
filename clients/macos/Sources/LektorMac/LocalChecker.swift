import AppKit
import Foundation

struct LocalHint: Identifiable, Equatable {
    let id: String
    let range: NSRange
    let original: String
    let suggestion: String
    let kind: String // "spelling" or "grammar"
}

enum LocalChecker {
    /// Runs macOS's native NSSpellChecker (<5ms, 100% offline, zero API calls).
    @MainActor
    static func check(text: String, language: LanguageCode) -> [LocalHint] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return [] }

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

        var hints: [LocalHint] = []
        var seen = Set<String>()

        for match in results {
            guard hints.count < 6 else { break }
            guard match.range.location != NSNotFound,
                  match.range.location + match.range.length <= nsText.length else {
                continue
            }

            let original = nsText.substring(with: match.range)
            if original.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                continue
            }

            if match.resultType == NSTextCheckingResult.CheckingType.spelling {
                let guesses = checker.guesses(
                    forWordRange: match.range,
                    in: text,
                    language: langCode,
                    inSpellDocumentWithTag: 0
                )
                if let top = guesses?.first, top != original {
                    let key = "\(match.range.location):\(original):\(top)"
                    if seen.insert(key).inserted {
                        hints.append(
                            LocalHint(
                                id: key,
                                range: match.range,
                                original: original,
                                suggestion: top,
                                kind: "spelling"
                            )
                        )
                    }
                }
            } else if match.resultType == NSTextCheckingResult.CheckingType.grammar,
                      let details = match.grammarDetails {
                for detail in details {
                    if let desc = detail[NSGrammarUserDescription] as? String, !desc.isEmpty {
                        let key = "\(match.range.location):grammar:\(desc)"
                        if seen.insert(key).inserted {
                            hints.append(
                                LocalHint(
                                    id: key,
                                    range: match.range,
                                    original: original,
                                    suggestion: desc,
                                    kind: "grammar"
                                )
                            )
                        }
                    }
                }
            }
        }

        return hints
    }

    /// Safely replaces the hint's NSRange in the given string (for spelling quick-fixes).
    static func apply(hint: LocalHint, to text: String) -> String {
        guard hint.kind == "spelling" else { return text }
        let nsText = text as NSString
        guard hint.range.location != NSNotFound,
              hint.range.location + hint.range.length <= nsText.length else {
            return text
        }
        return nsText.replacingCharacters(in: hint.range, with: hint.suggestion)
    }

    /// Applies all spelling fixes from right-to-left so earlier edits never shift later ranges.
    static func applyAllSpellingFixes(to text: String, hints: [LocalHint]) -> String {
        let spellingHints = hints
            .filter { $0.kind == "spelling" }
            .sorted { $0.range.location > $1.range.location }

        var mutable = text as NSString
        for hint in spellingHints {
            if hint.range.location != NSNotFound,
               hint.range.location + hint.range.length <= mutable.length {
                mutable = mutable.replacingCharacters(in: hint.range, with: hint.suggestion) as NSString
            }
        }
        return mutable as String
    }
}

import Foundation
import LektorCore

/// Zero-dependency Swift test runner (works with bare macOS Command Line Tools as well as Xcode).
@main
struct LektorCoreTestsMain {
    static func main() {
        var passed = 0
        var failed = 0

        func assertEqual(_ name: String, _ actual: String, _ expected: String) {
            if actual == expected {
                print("PASS  \(name)")
                passed += 1
            } else {
                fputs("FAIL  \(name)\n  expected: \(expected.debugDescription)\n  actual:   \(actual.debugDescription)\n", stderr)
                failed += 1
            }
        }

        // 1. Indentation & trailing whitespace (preserves markdown bullets)
        do {
            let input = "   Hello world.   \n  - bullet stays indented"
            let hints = StyleAndFormatChecker.check(text: input)
            let fixed = StyleAndFormatChecker.applyAllAutoFixes(to: input, hints: hints)
            assertEqual("testIndentationAndTrailingWhitespace", fixed, "Hello world.\n  - bullet stays indented")
        }

        // 2. Repeated words & double spaces
        do {
            let input = "This is  the the best tool."
            let hints = StyleAndFormatChecker.check(text: input)
            let fixed = StyleAndFormatChecker.applyAllAutoFixes(to: input, hints: hints)
            assertEqual("testRepeatedWordsAndDoubleSpaces", fixed, "This is the best tool.")
        }

        // 3. Punctuation spacing & sentence capitalization
        do {
            let input = "hello ,world.Next sentence."
            let hints = StyleAndFormatChecker.check(text: input)
            let fixed = StyleAndFormatChecker.applyAllAutoFixes(to: input, hints: hints)
            assertEqual("testPunctuationSpacingAndSentenceCapitalization", fixed, "Hello, world. Next sentence.")
        }

        // 4. English a/an agreement with vowel-sound exceptions
        do {
            let input = "I ate a apple and read an book at a university for a hour."
            let hints = StyleAndFormatChecker.check(text: input, languageCode: "en")
            let fixed = StyleAndFormatChecker.applyAllAutoFixes(to: input, hints: hints)
            assertEqual(
                "testEnglishArticleAgreementWithExceptions",
                fixed,
                "I ate an apple and read a book at a university for an hour."
            )
        }

        // 5. German skips English article rules and preserves umlauts
        do {
            let input = "   ich habe  ein großes Haus ."
            let hints = StyleAndFormatChecker.check(text: input, languageCode: "de")
            let fixed = StyleAndFormatChecker.applyAllAutoFixes(to: input, hints: hints)
            assertEqual("testGermanSkipsEnglishArticleRuleAndPreservesUmlauts", fixed, "Ich habe ein großes Haus.")
        }

        // 6. WordDiff computes clean delete/insert ops for Direct Mode
        do {
            let ops = WordDiff.compute(original: "I buyed milk.", rewritten: "I bought milk.")
            let reconstructed = ops.filter { $0.op != "delete" }.map { $0.text }.joined()
            assertEqual("testWordDiffReconstructsRewrittenText", reconstructed, "I bought milk.")
        }

        // 7. Expanded English grammar rules (discuss about, could of, alot, in order to)
        do {
            let input = "We should discuss about alot of topics in order to finish."
            let hints = StyleAndFormatChecker.check(text: input, languageCode: "en")
            let fixed = StyleAndFormatChecker.applyAllAutoFixes(to: input, hints: hints)
            assertEqual("testExpandedEnglishGrammarRules", fixed, "We should discuss a lot of topics to finish.")
        }

        // 8. Expanded German Duden typography & common traps
        do {
            let input = "Wir brauchen z.B. ein bischen Zeit, d.h. danke im vorraus."
            let hints = StyleAndFormatChecker.check(text: input, languageCode: "de")
            let fixed = StyleAndFormatChecker.applyAllAutoFixes(to: input, hints: hints)
            assertEqual("testExpandedGermanRules", fixed, "Wir brauchen z. B. ein bisschen Zeit, d. h. danke im Voraus.")
        }

        print("\nLektorCoreTests: \(passed) passed, \(failed) failed")
        if failed > 0 {
            exit(1)
        }
    }
}

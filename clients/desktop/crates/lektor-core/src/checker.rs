use crate::languages::{looks_likely_german, LanguageCode};
use crate::security::MAX_LIVE_SCAN_CHARS;
use harper_core::linting::{LintGroup, LintKind, Linter, Suggestion};
use harper_core::spell::FstDictionary;
use harper_core::{Dialect, Document};
use regex::Regex;
use serde::{Deserialize, Serialize};
use std::collections::HashSet;
use std::sync::{Arc, OnceLock};

/// Category of an offline hint (matches Editorial Ink & Teal underline colors).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum HintKind {
    Spelling,
    Grammar,
    Formatting,
}

/// Deterministic `0 ms` or embedded deep offline hint using UTF-8 byte offsets.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct LocalHint {
    pub id: String,
    pub start: usize,
    pub end: usize,
    pub original: String,
    pub suggestion: String,
    pub kind: HintKind,
    pub reason: String,
    pub is_auto_fixable: bool,
}

fn compile_regex(pattern: &str) -> Option<Regex> {
    Regex::new(pattern).ok()
}

fn double_space_re() -> Option<&'static Regex> {
    static RE: OnceLock<Option<Regex>> = OnceLock::new();
    RE.get_or_init(|| compile_regex(r"[ \u{00A0}]{2,}"))
        .as_ref()
}

fn space_before_punct_re() -> Option<&'static Regex> {
    static RE: OnceLock<Option<Regex>> = OnceLock::new();
    RE.get_or_init(|| compile_regex(r" +([,.;:!?])")).as_ref()
}

fn repeated_word_re() -> Option<&'static Regex> {
    static RE: OnceLock<Option<Regex>> = OnceLock::new();
    RE.get_or_init(|| compile_regex(r"\b([A-Za-zÄÖÜäöüß]{2,})\s+([A-Za-zÄÖÜäöüß]{2,})\b"))
        .as_ref()
}

fn duden_abbr_re() -> Option<&'static Regex> {
    static RE: OnceLock<Option<Regex>> = OnceLock::new();
    RE.get_or_init(|| compile_regex(r"\b(z\.B\.|d\.h\.|u\.a\.|o\.ä\.|u\.U\.|v\.a\.)"))
        .as_ref()
}

fn en_traps_re() -> Option<&'static Regex> {
    static RE: OnceLock<Option<Regex>> = OnceLock::new();
    RE.get_or_init(|| {
        compile_regex(r"(?i)\b(could of|should of|would of|alot|recieve|seperate|definately|occured|untill|teh|adn|wich|becuase)\b")
    })
    .as_ref()
}

fn en_article_re() -> Option<&'static Regex> {
    static RE: OnceLock<Option<Regex>> = OnceLock::new();
    RE.get_or_init(|| compile_regex(r"\b([Aa]n?)\s+([A-Za-z]{2,})\b"))
        .as_ref()
}

fn is_protected_span(original: &str, protected_lower: &HashSet<String>) -> bool {
    let trimmed = original.trim().to_lowercase();
    !trimmed.is_empty() && protected_lower.contains(&trimmed)
}

fn needs_an(word: &str) -> bool {
    let lower = word.to_lowercase();
    // Silent-h exceptions ("an hour", "an honest", "an honor")
    if ["hour", "honest", "honor", "honour", "heir"]
        .iter()
        .any(|p| lower.starts_with(p))
    {
        return true;
    }
    // Consonant-sound vowel prefixes ("a university", "a user", "a European", "a one-time", "a utility")
    if [
        "uni", "use", "usu", "eur", "one", "once", "ubiq", "utop", "ukrain", "util", "ukulele",
        "eul", "eup",
    ]
    .iter()
    .any(|p| lower.starts_with(p))
    {
        return false;
    }
    matches!(lower.chars().next(), Some('a' | 'e' | 'i' | 'o' | 'u'))
}

/// Runs deterministic `0 ms` spelling, grammar, and formatting checks offline.
pub fn check_local(
    text: &str,
    language: LanguageCode,
    protected_terms: &[String],
) -> Vec<LocalHint> {
    if text.is_empty() || text.chars().count() > MAX_LIVE_SCAN_CHARS {
        return Vec::new();
    }

    let protected_lower: HashSet<String> = protected_terms
        .iter()
        .map(|t| t.trim().to_lowercase())
        .filter(|t| !t.is_empty())
        .collect();

    let is_german = match language {
        LanguageCode::De => true,
        LanguageCode::Auto => looks_likely_german(text),
        _ => false,
    };

    let mut hints = Vec::new();
    collect_formatting_and_repeat_hints(text, &protected_lower, &mut hints);
    if matches!(language, LanguageCode::De | LanguageCode::Auto)
        && (language == LanguageCode::De || is_german)
    {
        collect_duden_hints(text, &protected_lower, &mut hints);
    }
    let mut deep_hints = Vec::new();
    if !is_german && matches!(language, LanguageCode::Auto | LanguageCode::En) {
        collect_english_hints(text, &protected_lower, &mut hints);
        deep_hints = collect_harper_en_hints(text, &protected_lower);
    }

    merge_hints(hints, deep_hints)
}

fn harper_dict() -> &'static Arc<FstDictionary> {
    static DICT: OnceLock<Arc<FstDictionary>> = OnceLock::new();
    DICT.get_or_init(FstDictionary::curated)
}

fn harper_linter() -> &'static std::sync::Mutex<LintGroup> {
    static LINTER: OnceLock<std::sync::Mutex<LintGroup>> = OnceLock::new();
    LINTER.get_or_init(|| {
        std::sync::Mutex::new(LintGroup::new_curated(
            Arc::clone(harper_dict()),
            Dialect::American,
        ))
    })
}

fn collect_harper_en_hints(text: &str, protected_lower: &HashSet<String>) -> Vec<LocalHint> {
    let dict = harper_dict();
    let doc = Document::new_plain_english(text, dict.as_ref());
    let lints = {
        let Ok(mut linter) = harper_linter().lock() else {
            return Vec::new();
        };
        linter.lint(&doc)
    };

    let mut char_offsets: Vec<usize> = text.char_indices().map(|(b, _)| b).collect();
    char_offsets.push(text.len());

    let mut out = Vec::new();
    for lint in lints {
        let Some(&start) = char_offsets.get(lint.span.start) else {
            continue;
        };
        let Some(&end) = char_offsets.get(lint.span.end) else {
            continue;
        };
        if start >= end || end > text.len() {
            continue;
        }
        let original = &text[start..end];
        if is_protected_span(original, protected_lower) {
            continue;
        }

        let (suggestion, is_auto_fixable) = match lint.suggestions.first() {
            Some(Suggestion::ReplaceWith(chars)) => (chars.iter().collect::<String>(), true),
            Some(Suggestion::Remove) => (String::new(), true),
            Some(Suggestion::InsertAfter(chars)) => {
                let mut combined = original.to_owned();
                combined.extend(chars.iter());
                (combined, true)
            }
            None => (original.to_owned(), false),
        };

        let kind = match lint.lint_kind {
            LintKind::Spelling => HintKind::Spelling,
            LintKind::Formatting | LintKind::Punctuation => HintKind::Formatting,
            _ => HintKind::Grammar,
        };

        out.push(LocalHint {
            id: format!("harper:{start}:{end}"),
            start,
            end,
            original: original.to_owned(),
            suggestion,
            kind,
            reason: lint.message,
            is_auto_fixable,
        });
    }
    out
}

fn collect_formatting_and_repeat_hints(
    text: &str,
    protected_lower: &HashSet<String>,
    hints: &mut Vec<LocalHint>,
) {
    if let Some(re) = double_space_re() {
        for m in re.find_iter(text) {
            hints.push(LocalHint {
                id: format!("fmt:space:{}", m.start()),
                start: m.start(),
                end: m.end(),
                original: m.as_str().to_owned(),
                suggestion: " ".to_owned(),
                kind: HintKind::Formatting,
                reason: "Collapse multiple spaces into a single space.".to_owned(),
                is_auto_fixable: true,
            });
        }
    }

    if let Some(re) = space_before_punct_re() {
        for caps in re.captures_iter(text) {
            if let (Some(full), Some(punct)) = (caps.get(0), caps.get(1)) {
                hints.push(LocalHint {
                    id: format!("fmt:punct:{}", full.start()),
                    start: full.start(),
                    end: full.end(),
                    original: full.as_str().to_owned(),
                    suggestion: punct.as_str().to_owned(),
                    kind: HintKind::Formatting,
                    reason: "Remove extra space before punctuation.".to_owned(),
                    is_auto_fixable: true,
                });
            }
        }
    }

    if let Some(re) = repeated_word_re() {
        for caps in re.captures_iter(text) {
            if let (Some(full), Some(w1), Some(w2)) = (caps.get(0), caps.get(1), caps.get(2)) {
                if w1.as_str().to_lowercase() == w2.as_str().to_lowercase()
                    && !is_protected_span(w1.as_str(), protected_lower)
                {
                    hints.push(LocalHint {
                        id: format!("gram:repeat:{}", full.start()),
                        start: full.start(),
                        end: full.end(),
                        original: full.as_str().to_owned(),
                        suggestion: w1.as_str().to_owned(),
                        kind: HintKind::Grammar,
                        reason: format!("Repeated word '{}'.", w1.as_str()),
                        is_auto_fixable: true,
                    });
                }
            }
        }
    }
}

fn collect_duden_hints(text: &str, protected_lower: &HashSet<String>, hints: &mut Vec<LocalHint>) {
    if let Some(re) = duden_abbr_re() {
        for m in re.find_iter(text) {
            if is_protected_span(m.as_str(), protected_lower) {
                continue;
            }
            let suggestion = match m.as_str() {
                "z.B." => "z. B.",
                "d.h." => "d. h.",
                "u.a." => "u. a.",
                "o.ä." => "o. ä.",
                "u.U." => "u. U.",
                "v.a." => "v. a.",
                _ => continue,
            };
            hints.push(LocalHint {
                id: format!("de:duden:{}", m.start()),
                start: m.start(),
                end: m.end(),
                original: m.as_str().to_owned(),
                suggestion: suggestion.to_owned(),
                kind: HintKind::Formatting,
                reason: "Duden spacing requires a space in German abbreviations.".to_owned(),
                is_auto_fixable: true,
            });
        }
    }
}

fn collect_english_hints(
    text: &str,
    protected_lower: &HashSet<String>,
    hints: &mut Vec<LocalHint>,
) {
    if let Some(re) = en_traps_re() {
        for m in re.find_iter(text) {
            let orig = m.as_str();
            if is_protected_span(orig, protected_lower) {
                continue;
            }
            let lower = orig.to_lowercase();
            let (replacement, kind, reason) = match lower.as_str() {
                "could of" => ("could have", HintKind::Grammar, "Use 'could have'."),
                "should of" => ("should have", HintKind::Grammar, "Use 'should have'."),
                "would of" => ("would have", HintKind::Grammar, "Use 'would have'."),
                "alot" => ("a lot", HintKind::Spelling, "Spell as two words: 'a lot'."),
                "recieve" => ("receive", HintKind::Spelling, "Spelling: 'receive'."),
                "seperate" => ("separate", HintKind::Spelling, "Spelling: 'separate'."),
                "definately" => ("definitely", HintKind::Spelling, "Spelling: 'definitely'."),
                "occured" => ("occurred", HintKind::Spelling, "Spelling: 'occurred'."),
                "untill" => ("until", HintKind::Spelling, "Spelling: 'until'."),
                "teh" => ("the", HintKind::Spelling, "Typo: 'the'."),
                "adn" => ("and", HintKind::Spelling, "Typo: 'and'."),
                "wich" => ("which", HintKind::Spelling, "Typo: 'which'."),
                "becuase" => ("because", HintKind::Spelling, "Typo: 'because'."),
                _ => continue,
            };
            let suggestion = preserve_initial_case(orig, replacement);
            hints.push(LocalHint {
                id: format!("en:trap:{}", m.start()),
                start: m.start(),
                end: m.end(),
                original: orig.to_owned(),
                suggestion,
                kind,
                reason: reason.to_owned(),
                is_auto_fixable: true,
            });
        }
    }

    if let Some(re) = en_article_re() {
        for caps in re.captures_iter(text) {
            if let (Some(full), Some(art), Some(next_word)) =
                (caps.get(0), caps.get(1), caps.get(2))
            {
                if is_protected_span(next_word.as_str(), protected_lower)
                    || next_word.as_str().chars().all(char::is_uppercase)
                {
                    continue;
                }
                let want_an = needs_an(next_word.as_str());
                let is_an = art.as_str().eq_ignore_ascii_case("an");
                if want_an != is_an {
                    let fixed_art =
                        preserve_initial_case(art.as_str(), if want_an { "an" } else { "a" });
                    hints.push(LocalHint {
                        id: format!("en:article:{}", full.start()),
                        start: art.start(),
                        end: art.end(),
                        original: art.as_str().to_owned(),
                        suggestion: fixed_art.clone(),
                        kind: HintKind::Grammar,
                        reason: format!("Use '{}' before '{}'.", fixed_art, next_word.as_str()),
                        is_auto_fixable: true,
                    });
                }
            }
        }
    }
}

fn preserve_initial_case(original: &str, replacement: &str) -> String {
    let mut orig_chars = original.chars();
    let is_upper = orig_chars.next().is_some_and(char::is_uppercase);
    if !is_upper {
        return replacement.to_owned();
    }
    let mut rep_chars = replacement.chars();
    match rep_chars.next() {
        Some(first) => first.to_uppercase().collect::<String>() + rep_chars.as_str(),
        None => String::new(),
    }
}

/// Merges base `0 ms` hints with deep offline hints (e.g., Harper), deduplicating overlaps.
/// Auto-fixable deep hints upgrade non-fixable base advisories on overlapping spans.
pub fn merge_hints(base: Vec<LocalHint>, deep: Vec<LocalHint>) -> Vec<LocalHint> {
    let mut merged: Vec<LocalHint> = Vec::new();
    for h in base.into_iter().chain(deep) {
        if h.start >= h.end {
            continue;
        }
        if let Some(pos) = merged
            .iter()
            .position(|existing| existing.start < h.end && h.start < existing.end)
        {
            if !merged[pos].is_auto_fixable && h.is_auto_fixable {
                merged[pos] = h;
            }
        } else {
            merged.push(h);
        }
    }
    merged.sort_by_key(|h| h.start);
    merged
}

/// Applies all non-overlapping auto-fixable hints cleanly in reverse byte order.
pub fn apply_all_auto_fixes(text: &str, hints: &[LocalHint]) -> String {
    let mut fixable: Vec<&LocalHint> = hints
        .iter()
        .filter(|h| h.is_auto_fixable && h.start < h.end && h.end <= text.len())
        .collect();
    fixable.sort_by_key(|h| std::cmp::Reverse(h.start));

    let mut result = text.to_owned();
    let mut last_start = usize::MAX;
    for h in fixable {
        if h.end <= last_start && result.is_char_boundary(h.start) && result.is_char_boundary(h.end)
        {
            result.replace_range(h.start..h.end, &h.suggestion);
            last_start = h.start;
        }
    }
    result
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fixes_english_traps_articles_and_spacing() {
        let input = "I could of  seen a apple , and a university !";
        let hints = check_local(input, LanguageCode::En, &[]);
        let fixed = apply_all_auto_fixes(input, &hints);
        assert_eq!(fixed, "I could have seen an apple, and a university!");
    }

    #[test]
    fn applies_german_duden_spacing_and_skips_english_article_rule() {
        let input = "Wir nutzen z.B. d.h.  eine App.";
        let hints = check_local(input, LanguageCode::De, &[]);
        let fixed = apply_all_auto_fixes(input, &hints);
        assert_eq!(fixed, "Wir nutzen z. B. d. h. eine App.");
    }

    #[test]
    fn respects_protected_terms() {
        let input = "We love alot in our brand.";
        let hints = check_local(input, LanguageCode::En, &["alot".to_owned()]);
        assert_eq!(hints, Vec::<LocalHint>::new());
    }

    #[test]
    fn skips_live_scan_above_12000_chars() {
        let huge = "teh ".repeat(3500);
        assert_eq!(
            check_local(&huge, LanguageCode::En, &[]),
            Vec::<LocalHint>::new()
        );
    }

    #[test]
    fn embedded_harper_catches_deep_english_typos_offline() {
        let input = "This is an exmaple of offline grammar checking.";
        let hints = check_local(input, LanguageCode::En, &[]);
        assert!(
            hints
                .iter()
                .any(|h| h.original == "exmaple" && h.suggestion == "example"),
            "Expected embedded harper-core to catch 'exmaple' -> 'example', got: {hints:?}"
        );
    }
}

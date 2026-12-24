use serde::{Deserialize, Serialize};
use std::collections::HashSet;
use std::sync::OnceLock;

/// Supported writing & translation languages (11 curated languages + `Auto`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum LanguageCode {
    Auto,
    En,
    De,
    Fr,
    Es,
    It,
    Nl,
    Pt,
    Pl,
    Sv,
    Tr,
    Bn,
}

/// Supported writing/rewrite modes across all Lektor surfaces.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RewriteMode {
    FixGrammar,
    Rephrase,
    #[serde(rename = "improve_clarity", alias = "clarity")]
    Clarity,
    Concise,
    Professional,
    Casual,
    Academic,
    Translate,
}

/// Formal/informal register preference.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum FormalityLevel {
    Auto,
    Formal,
    Informal,
}

/// Capability metadata for each supported language (mirrors Gateway `LANGUAGE_META`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
pub struct LanguageMeta {
    pub code: LanguageCode,
    pub code_str: &'static str,
    pub name: &'static str,
    pub native_name: &'static str,
    pub deepl_target: Option<&'static str>,
    pub deepl_supports_formality: bool,
    pub supports_languagetool: bool,
    pub supports_harper: bool,
    pub formal_label: Option<&'static str>,
    pub informal_label: Option<&'static str>,
}

const LANGUAGES: [LanguageMeta; 11] = [
    LanguageMeta {
        code: LanguageCode::En,
        code_str: "en",
        name: "English",
        native_name: "English",
        deepl_target: Some("EN-US"),
        deepl_supports_formality: false,
        supports_languagetool: true,
        supports_harper: true,
        formal_label: None,
        informal_label: None,
    },
    LanguageMeta {
        code: LanguageCode::De,
        code_str: "de",
        name: "German",
        native_name: "Deutsch",
        deepl_target: Some("DE"),
        deepl_supports_formality: true,
        supports_languagetool: true,
        supports_harper: false,
        formal_label: Some("Sie"),
        informal_label: Some("du"),
    },
    LanguageMeta {
        code: LanguageCode::Fr,
        code_str: "fr",
        name: "French",
        native_name: "Français",
        deepl_target: Some("FR"),
        deepl_supports_formality: true,
        supports_languagetool: true,
        supports_harper: false,
        formal_label: Some("vous"),
        informal_label: Some("tu"),
    },
    LanguageMeta {
        code: LanguageCode::Es,
        code_str: "es",
        name: "Spanish",
        native_name: "Español",
        deepl_target: Some("ES"),
        deepl_supports_formality: true,
        supports_languagetool: true,
        supports_harper: false,
        formal_label: Some("usted"),
        informal_label: Some("tú"),
    },
    LanguageMeta {
        code: LanguageCode::It,
        code_str: "it",
        name: "Italian",
        native_name: "Italiano",
        deepl_target: Some("IT"),
        deepl_supports_formality: true,
        supports_languagetool: true,
        supports_harper: false,
        formal_label: Some("Lei"),
        informal_label: Some("tu"),
    },
    LanguageMeta {
        code: LanguageCode::Nl,
        code_str: "nl",
        name: "Dutch",
        native_name: "Nederlands",
        deepl_target: Some("NL"),
        deepl_supports_formality: true,
        supports_languagetool: true,
        supports_harper: false,
        formal_label: Some("u"),
        informal_label: Some("jij"),
    },
    LanguageMeta {
        code: LanguageCode::Pt,
        code_str: "pt",
        name: "Portuguese",
        native_name: "Português",
        deepl_target: Some("PT-PT"),
        deepl_supports_formality: true,
        supports_languagetool: true,
        supports_harper: false,
        formal_label: Some("senhor/senhora"),
        informal_label: Some("você/tu"),
    },
    LanguageMeta {
        code: LanguageCode::Pl,
        code_str: "pl",
        name: "Polish",
        native_name: "Polski",
        deepl_target: Some("PL"),
        deepl_supports_formality: true,
        supports_languagetool: true,
        supports_harper: false,
        formal_label: Some("Pan/Pani"),
        informal_label: Some("ty"),
    },
    LanguageMeta {
        code: LanguageCode::Sv,
        code_str: "sv",
        name: "Swedish",
        native_name: "Svenska",
        deepl_target: Some("SV"),
        deepl_supports_formality: false,
        supports_languagetool: true,
        supports_harper: false,
        formal_label: None,
        informal_label: None,
    },
    LanguageMeta {
        code: LanguageCode::Tr,
        code_str: "tr",
        name: "Turkish",
        native_name: "Türkçe",
        deepl_target: Some("TR"),
        deepl_supports_formality: false,
        supports_languagetool: false,
        supports_harper: false,
        formal_label: Some("siz"),
        informal_label: Some("sen"),
    },
    LanguageMeta {
        code: LanguageCode::Bn,
        code_str: "bn",
        name: "Bengali",
        native_name: "বাংলা",
        deepl_target: None,
        deepl_supports_formality: false,
        supports_languagetool: false,
        supports_harper: false,
        formal_label: Some("আপনি"),
        informal_label: Some("তুমি"),
    },
];

/// Returns all 11 supported writing/translation languages.
pub fn supported_languages() -> &'static [LanguageMeta] {
    &LANGUAGES
}

/// Looks up capability metadata for a concrete language (`Auto` returns `None`).
pub fn language_meta(code: LanguageCode) -> Option<&'static LanguageMeta> {
    LANGUAGES.iter().find(|m| m.code == code)
}

/// Normalizes a configured `[primary, secondary]` pair so both are distinct non-`Auto` codes.
pub fn normalize_language_pair(pair: (LanguageCode, LanguageCode)) -> (LanguageCode, LanguageCode) {
    let primary = if pair.0 == LanguageCode::Auto {
        LanguageCode::En
    } else {
        pair.0
    };
    let secondary = if pair.1 == LanguageCode::Auto || pair.1 == primary {
        if primary == LanguageCode::De {
            LanguageCode::En
        } else {
            LanguageCode::De
        }
    } else {
        pair.1
    };
    (primary, secondary)
}

const GERMAN_MARKER_LIST: &[&str] = &[
    "ich",
    "wir",
    "sie",
    "und",
    "oder",
    "aber",
    "nicht",
    "bitte",
    "danke",
    "hallo",
    "guten",
    "grüße",
    "gruesse",
    "viele",
    "freundlichen",
    "mit",
    "für",
    "fuer",
    "auf",
    "das",
    "der",
    "die",
    "den",
    "dem",
    "des",
    "ein",
    "eine",
    "einen",
    "einem",
    "einer",
    "ist",
    "sind",
    "wird",
    "werden",
    "kann",
    "können",
    "koennen",
    "möchte",
    "moechte",
    "haben",
    "wurde",
    "wurden",
    "hier",
    "zur",
    "zum",
    "bei",
    "nach",
    "auch",
    "noch",
    "schon",
    "sehr",
    "mehr",
    "wie",
    "was",
    "wer",
    "wo",
    "wann",
    "warum",
    "brauchen",
    "brauche",
    "neues",
    "neue",
    "aktualisierter",
    "aktualisierte",
    "plattform",
    "rückmeldung",
    "rueckmeldung",
    "erstellt",
    "bescheid",
    "termin",
    // Unambiguous everyday umlaut-free German words (excludes English false friends)
    "mich",
    "mir",
    "dich",
    "dir",
    "du",
    "ihr",
    "ihm",
    "ihn",
    "uns",
    "euch",
    "habe",
    "hast",
    "bin",
    "bist",
    "waren",
    "muss",
    "soll",
    "weil",
    "wenn",
    "seit",
    "gestern",
    "heute",
    "morgen",
    "leider",
    "gut",
    "gerne",
    "gern",
    "jetzt",
    "immer",
    "etwas",
    "nichts",
    "alles",
    "viel",
    "viele",
    "komplett",
    "geht",
    "komme",
    "kommt",
    "machen",
    "macht",
    "gemacht",
];

fn german_markers() -> &'static HashSet<&'static str> {
    static SET: OnceLock<HashSet<&'static str>> = OnceLock::new();
    SET.get_or_init(|| GERMAN_MARKER_LIST.iter().copied().collect())
}

fn english_markers() -> &'static HashSet<&'static str> {
    static SET: OnceLock<HashSet<&'static str>> = OnceLock::new();
    SET.get_or_init(|| {
        [
            "the", "and", "that", "this", "with", "from", "have", "has", "had", "for", "not",
            "are", "was", "were", "will", "would", "could", "should", "can", "please", "thanks",
            "thank", "hello", "we", "you", "they", "our", "your", "their", "need", "new", "again",
            "about", "into", "between", "meeting", "tomorrow", "report", "event",
        ]
        .into_iter()
        .collect()
    })
}

fn french_markers() -> &'static HashSet<&'static str> {
    static SET: OnceLock<HashSet<&'static str>> = OnceLock::new();
    SET.get_or_init(|| {
        [
            "bonjour", "merci", "avec", "pour", "dans", "nous", "vous", "sont", "cette", "mais",
            "aussi", "très", "être", "avoir", "faire", "demain", "réunion", "salut",
        ]
        .into_iter()
        .collect()
    })
}

fn spanish_markers() -> &'static HashSet<&'static str> {
    static SET: OnceLock<HashSet<&'static str>> = OnceLock::new();
    SET.get_or_init(|| {
        [
            "hola", "gracias", "para", "con", "por", "como", "pero", "este", "esta", "también",
            "mañana", "reunión", "nosotros", "ustedes", "buenos", "buenas", "necesito",
        ]
        .into_iter()
        .collect()
    })
}

/// Strips quoted substrings (`"..."`, `„..."`, `«...»`) so quoted foreign titles do not skew
/// surrounding prose language detection.
fn strip_quoted_spans(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    let mut in_quote = false;
    for ch in text.chars() {
        match ch {
            '"' | '„' | '“' | '”' | '«' | '»' => {
                in_quote = !in_quote;
                out.push(' ');
            }
            _ if !in_quote => out.push(ch),
            _ => {}
        }
    }
    out
}

fn tokenize_words(text: &str) -> Vec<String> {
    text.split(|c: char| !c.is_alphabetic())
        .filter(|s| !s.is_empty())
        .map(str::to_lowercase)
        .collect()
}

/// Returns `true` if `text` contains Bengali Unicode script (`U+0980..=U+09FF`).
pub fn contains_bengali_script(text: &str) -> bool {
    text.chars().any(|c| ('\u{0980}'..='\u{09FF}').contains(&c))
}

/// Deterministic `0 ms` German vs. English heuristic (mirrors `HarperOutputParser.looksLikelyGerman`,
/// `background.js`, and `prompts.py`).
pub fn looks_likely_german(text: &str) -> bool {
    let stripped = strip_quoted_spans(text);
    let sample = if stripped.trim().is_empty() {
        text
    } else {
        stripped.as_str()
    };

    let words = tokenize_words(sample);
    if words.is_empty() {
        return false;
    }

    let de_set = german_markers();
    let en_set = english_markers();

    let mut de_hits: usize = 0;
    let mut en_hits: usize = 0;
    for w in &words {
        if de_set.contains(w.as_str()) {
            de_hits += 1;
        }
        if en_set.contains(w.as_str()) {
            en_hits += 1;
        }
    }

    if de_hits >= 2 && de_hits > en_hits {
        return true;
    }
    if en_hits >= 2 && en_hits > de_hits {
        return false;
    }

    let has_umlaut = sample
        .chars()
        .any(|c| matches!(c, 'ä' | 'ö' | 'ü' | 'ß' | 'Ä' | 'Ö' | 'Ü'));
    if has_umlaut && de_hits >= 1 && en_hits == 0 {
        return true;
    }
    if has_umlaut && words.len() <= 4 && en_hits == 0 {
        return true;
    }
    de_hits > en_hits
}

/// Detects the dominant language among a configured `[primary, secondary]` pair.
pub fn resolve_translation_target(
    text: &str,
    requested: LanguageCode,
    pair: (LanguageCode, LanguageCode),
) -> LanguageCode {
    if requested != LanguageCode::Auto {
        return requested;
    }
    let (primary, secondary) = normalize_language_pair(pair);

    // Script-based fast path for Bengali
    if primary == LanguageCode::Bn || secondary == LanguageCode::Bn {
        if contains_bengali_script(text) {
            return if primary == LanguageCode::Bn {
                secondary
            } else {
                primary
            };
        }
        return LanguageCode::Bn;
    }

    // German / English pair uses the battle-tested bilingual heuristic
    if (primary == LanguageCode::En && secondary == LanguageCode::De)
        || (primary == LanguageCode::De && secondary == LanguageCode::En)
    {
        return if looks_likely_german(text) {
            LanguageCode::En
        } else {
            LanguageCode::De
        };
    }

    // Generic marker scoring for other Latin-script pairs (FR, ES, etc.)
    let stripped = strip_quoted_spans(text);
    let words = tokenize_words(if stripped.trim().is_empty() {
        text
    } else {
        stripped.as_str()
    });

    let score = |lang: LanguageCode| -> usize {
        let set: Option<&HashSet<&str>> = match lang {
            LanguageCode::En => Some(english_markers()),
            LanguageCode::De => Some(german_markers()),
            LanguageCode::Fr => Some(french_markers()),
            LanguageCode::Es => Some(spanish_markers()),
            _ => None,
        };
        set.map_or(0, |s| {
            words.iter().filter(|w| s.contains(w.as_str())).count()
        })
    };

    if score(primary) >= score(secondary) {
        secondary
    } else {
        primary
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn casual_umlaut_free_german_with_english_loanwords_detects_german() {
        let sample =
            "Hi! Sorry ich liege seit gestern leider komplett flach. Hat mich gut erwischt.";
        assert!(looks_likely_german(sample));
        assert_eq!(
            resolve_translation_target(
                sample,
                LanguageCode::Auto,
                (LanguageCode::En, LanguageCode::De)
            ),
            LanguageCode::En
        );
    }

    #[test]
    fn english_false_friends_stay_english() {
        let sample = "The hat was worn in the war and will stay here.";
        assert!(!looks_likely_german(sample));
        assert_eq!(
            resolve_translation_target(
                sample,
                LanguageCode::Auto,
                (LanguageCode::En, LanguageCode::De)
            ),
            LanguageCode::De
        );
    }

    #[test]
    fn english_prose_with_quoted_german_title_stays_english() {
        let sample = r#"We have a new Event in Pretix, the "BAKEA-Präsenztreffen - Exportkontrollen zwischen Regulierung und Praxis" and we need the Stripe Connection again."#;
        assert!(!looks_likely_german(sample));
    }

    #[test]
    fn bengali_script_switches_auto_direction() {
        let bn_text = "আপনি কেমন আছেন? আগামীকাল মিটিং করা যাবে?";
        assert_eq!(
            resolve_translation_target(
                bn_text,
                LanguageCode::Auto,
                (LanguageCode::En, LanguageCode::Bn)
            ),
            LanguageCode::En
        );
        let en_text = "Can we move the meeting to tomorrow?";
        assert_eq!(
            resolve_translation_target(
                en_text,
                LanguageCode::Auto,
                (LanguageCode::En, LanguageCode::Bn)
            ),
            LanguageCode::Bn
        );
    }

    #[test]
    fn language_registry_exposes_eleven_languages_and_deepl_capability() {
        assert_eq!(supported_languages().len(), 11);
        let bn = language_meta(LanguageCode::Bn);
        assert!(bn.is_some());
        assert_eq!(bn.and_then(|m| m.deepl_target), None);
        let de = language_meta(LanguageCode::De);
        assert_eq!(de.and_then(|m| m.deepl_target), Some("DE"));
    }
}

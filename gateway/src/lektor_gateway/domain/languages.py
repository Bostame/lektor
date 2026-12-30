"""Pure language metadata, normalization, and deterministic language detection (zero I/O)."""

from __future__ import annotations

import re
from dataclasses import dataclass

from lektor_gateway.domain.models import LanguageCode


@dataclass(frozen=True)
class LanguageMeta:
    code: LanguageCode
    name: str
    style_note: str
    formal_register: str
    informal_register: str
    preserve_register: str
    deepl_target: str | None
    deepl_supports_formality: bool
    lt_code: str | None
    native_name: str = ""
    supports_harper: bool = False


LANGUAGE_META: dict[LanguageCode, LanguageMeta] = {
    LanguageCode.EN: LanguageMeta(
        code=LanguageCode.EN,
        name="English",
        native_name="English",
        style_note="natural, idiomatic English",
        formal_register="Use a polished, formal English register.",
        informal_register="Use a warm, natural, casual English register.",
        preserve_register="",
        deepl_target="EN-US",
        deepl_supports_formality=False,
        lt_code="en-US",
        supports_harper=True,
    ),
    LanguageCode.DE: LanguageMeta(
        code=LanguageCode.DE,
        name="German",
        style_note=(
            "idiomatic standard German (Neue deutsche Rechtschreibung, "
            "proper noun capitalization, accurate compound words and comma placement)"
        ),
        formal_register="Use formal register (in German: formal 'Sie' / 'Ihr').",
        informal_register="Use informal register (in German: informal 'du' / 'ihr').",
        preserve_register="Strictly preserve the author's existing 'Sie' vs 'du' form of address.",
        deepl_target="DE",
        deepl_supports_formality=True,
        lt_code="de-DE",
    ),
    LanguageCode.FR: LanguageMeta(
        code=LanguageCode.FR,
        name="French",
        style_note=(
            "idiomatic standard French (accurate accents, gender/number agreement, and spacing)"
        ),
        formal_register="Use formal register (in French: formal 'vous' / 'votre').",
        informal_register="Use informal register (in French: informal 'tu' / 'ton').",
        preserve_register="Preserve the author's existing 'vous' vs 'tu' form of address.",
        deepl_target="FR",
        deepl_supports_formality=True,
        lt_code="fr",
    ),
    LanguageCode.ES: LanguageMeta(
        code=LanguageCode.ES,
        name="Spanish",
        style_note="idiomatic standard Spanish (accurate accents, punctuation, and agreement)",
        formal_register="Use formal register (in Spanish: formal 'usted').",
        informal_register="Use informal register (in Spanish: informal 'tú').",
        preserve_register="Preserve the author's existing 'usted' vs 'tú' form of address.",
        deepl_target="ES",
        deepl_supports_formality=True,
        lt_code="es",
    ),
    LanguageCode.IT: LanguageMeta(
        code=LanguageCode.IT,
        name="Italian",
        style_note="idiomatic standard Italian (accurate accents, agreement, and punctuation)",
        formal_register="Use formal register (in Italian: formal 'Lei').",
        informal_register="Use informal register (in Italian: informal 'tu').",
        preserve_register="Preserve the author's existing 'Lei' vs 'tu' form of address.",
        deepl_target="IT",
        deepl_supports_formality=True,
        lt_code="it",
    ),
    LanguageCode.NL: LanguageMeta(
        code=LanguageCode.NL,
        name="Dutch",
        style_note="idiomatic standard Dutch (accurate compound words and spelling)",
        formal_register="Use formal register (in Dutch: formal 'u' / 'uw').",
        informal_register="Use informal register (in Dutch: informal 'jij' / 'je').",
        preserve_register="Preserve the author's existing 'u' vs 'jij/je' form of address.",
        deepl_target="NL",
        deepl_supports_formality=True,
        lt_code="nl",
    ),
    LanguageCode.PT: LanguageMeta(
        code=LanguageCode.PT,
        name="Portuguese",
        style_note="idiomatic standard Portuguese (accurate diacritics and agreement)",
        formal_register="Use formal register (polite formal Portuguese workplace phrasing).",
        informal_register="Use warm, natural informal Portuguese register.",
        preserve_register="Preserve the author's existing level of formality.",
        deepl_target="PT-PT",
        deepl_supports_formality=True,
        lt_code="pt-PT",
    ),
    LanguageCode.PL: LanguageMeta(
        code=LanguageCode.PL,
        name="Polish",
        style_note="idiomatic standard Polish (accurate diacritics, cases, and punctuation)",
        formal_register="Use formal register (in Polish: formal 'Pan' / 'Pani' / 'Państwo').",
        informal_register="Use informal register (in Polish: informal 'ty').",
        preserve_register="Preserve the author's existing formal vs informal Polish address.",
        deepl_target="PL",
        deepl_supports_formality=True,
        lt_code="pl-PL",
    ),
    LanguageCode.SV: LanguageMeta(
        code=LanguageCode.SV,
        name="Swedish",
        style_note="idiomatic standard Swedish (accurate compound words and spelling)",
        formal_register="Use a polished, courteous formal Swedish register.",
        informal_register="Use a warm, natural conversational Swedish register.",
        preserve_register="Preserve the author's existing Swedish tone.",
        deepl_target="SV",
        deepl_supports_formality=False,
        lt_code="sv",
    ),
    LanguageCode.TR: LanguageMeta(
        code=LanguageCode.TR,
        name="Turkish",
        style_note="idiomatic standard Turkish (accurate diacritics, suffixes, and punctuation)",
        formal_register="Use formal register (in Turkish: formal 'siz' / 'sizin').",
        informal_register="Use informal register (in Turkish: informal 'sen' / 'senin').",
        preserve_register="Preserve the author's existing 'siz' vs 'sen' form of address.",
        deepl_target="TR",
        deepl_supports_formality=False,
        lt_code=None,
    ),
    LanguageCode.BN: LanguageMeta(
        code=LanguageCode.BN,
        name="Bengali",
        native_name="বাংলা",
        style_note=(
            "natural, idiomatic standard Bengali (বাংলা) using accurate Bengali script, "
            "spelling, and natural phrasing"
        ),
        formal_register="Use formal Bengali register ('আপনি' / 'আপনার').",
        informal_register="Use friendly informal Bengali register ('তুমি' / 'তোমার').",
        preserve_register="Preserve existing Bengali 'আপনি'/'তুমি' register if clear.",
        deepl_target=None,
        deepl_supports_formality=False,
        lt_code=None,
    ),
}


def normalize_language_pair(
    language_pair: tuple[LanguageCode, LanguageCode] | None,
) -> tuple[LanguageCode, LanguageCode]:
    """Normalize optional language pair to two distinct concrete languages (default EN <-> DE)."""
    if not language_pair or len(language_pair) != 2:
        return (LanguageCode.EN, LanguageCode.DE)
    primary, secondary = language_pair
    if primary == LanguageCode.AUTO:
        primary = LanguageCode.EN
    if secondary == LanguageCode.AUTO or secondary == primary:
        secondary = LanguageCode.DE if primary != LanguageCode.DE else LanguageCode.EN
    return (primary, secondary)


_WORD_RE = re.compile(r"[A-Za-zÀ-ÖØ-öø-ÿĀ-žĞğİıŞş]+")
_QUOTED_SPAN_RE = re.compile(r'["“„«][^"”«»\n]{2,160}["”»]')
_UMLAUT_CHARS = frozenset("ßäöüÄÖÜ")
_GERMAN_MARKERS = frozenset(
    {
        "ich", "mich", "mir", "dich", "dir", "du", "ihr", "ihm", "ihn", "uns", "euch",
        "und", "nicht", "bitte", "danke", "wir", "sie", "haben", "habe", "hast", "bin",
        "bist", "waren", "kann", "können", "werden", "würde", "muss", "soll", "sehr",
        "auch", "noch", "schon", "oder", "aber", "weil", "wenn", "mit", "auf", "aus",
        "bei", "nach", "von", "zum", "zur", "seit", "ist", "sind", "der", "die", "das",
        "dass", "den", "dem", "des", "ein", "eine", "einen", "einem", "einer", "es",
        "hier", "im", "am", "zu", "für", "über", "diese", "dieser", "dieses", "mein",
        "meine", "unser", "unsere", "gestern", "heute", "morgen", "leider", "gut",
        "gerne", "gern", "jetzt", "immer", "etwas", "nichts", "alles", "viel", "viele",
        "komplett", "geht", "komme", "kommt", "machen", "macht", "gemacht", "brauchen",
        "wieder", "zwischen", "sowie",
    }
)
_ENGLISH_MARKERS = frozenset(
    {
        "the", "and", "is", "are", "was", "were", "have", "has", "had", "we", "you",
        "they", "this", "that", "these", "those", "with", "from", "for", "not", "can",
        "could", "would", "should", "will", "need", "please", "thanks", "thank", "our",
        "your", "their", "about", "again", "new", "here", "there", "what", "when",
        "where", "which", "who", "how", "but", "because",
    }
)
_EXTRA_LANG_MARKERS: dict[LanguageCode, tuple[frozenset[str], frozenset[str]]] = {
    LanguageCode.FR: (
        frozenset({
            "le", "la", "les", "de", "des", "du", "un", "une", "et", "est", "sont",
            "nous", "vous", "je", "tu", "il", "elle", "avec", "pour", "dans", "pas",
            "merci", "bonjour", "salut", "mais", "qui", "que", "sur", "votre", "notre",
        }),
        frozenset("éèêëàâçùûôîïœ"),
    ),
    LanguageCode.ES: (
        frozenset({
            "el", "la", "los", "las", "de", "del", "un", "una", "y", "es", "son",
            "nosotros", "usted", "ustedes", "yo", "con", "para", "por", "en", "no",
            "gracias", "hola", "pero", "que", "como", "esta", "este", "muy", "también",
        }),
        frozenset("ñáéíóúü¿¡"),
    ),
    LanguageCode.IT: (
        frozenset({
            "il", "lo", "la", "gli", "le", "di", "del", "della", "un", "una", "che",
            "non", "per", "con", "sono", "siamo", "grazie", "ciao", "buongiorno",
            "questo", "questa", "anche", "come", "molto", "nostro", "vostro",
        }),
        frozenset("àèéìòù"),
    ),
    LanguageCode.NL: (
        frozenset({
            "de", "het", "een", "en", "van", "ik", "je", "jij", "wij", "we", "met",
            "voor", "niet", "maar", "op", "aan", "zijn", "hebben", "dank", "bedankt",
            "hallo", "graag", "deze", "dit", "kunnen", "zullen", "wordt", "naar",
        }),
        frozenset("ëïéè"),
    ),
    LanguageCode.PT: (
        frozenset({
            "o", "a", "os", "as", "de", "do", "da", "um", "uma", "e", "é", "são",
            "nós", "você", "com", "para", "por", "em", "não", "obrigado", "olá",
            "mas", "que", "como", "muito", "nosso", "nossa", "também", "está",
        }),
        frozenset("ãõçáéíóúâêô"),
    ),
    LanguageCode.PL: (
        frozenset({
            "i", "w", "na", "z", "do", "nie", "to", "jest", "się", "że", "ale",
            "dla", "proszę", "dziękuję", "cześć", "dzień", "dobry", "bardzo", "nasz",
            "możemy", "czy", "jak", "przez", "oraz", "ten", "ta", "te",
        }),
        frozenset("ąćęłńóśźż"),
    ),
    LanguageCode.SV: (
        frozenset({
            "och", "att", "det", "som", "en", "ett", "jag", "vi", "du", "ni", "inte",
            "för", "med", "på", "är", "har", "kan", "tack", "hej", "men", "från",
            "till", "den", "detta", "vår", "eller", "skulle", "mycket",
        }),
        frozenset("åäö"),
    ),
    LanguageCode.TR: (
        frozenset({
            "ve", "bir", "bu", "için", "ile", "de", "da", "ben", "biz", "siz", "sen",
            "ama", "çok", "teşekkürler", "merhaba", "lütfen", "olarak", "daha", "en",
            "gibi", "var", "yok", "değil", "nasıl", "neden", "kadar", "sonra",
        }),
        frozenset("çğıİöşü"),
    ),
}
_BENGALI_CHAR_RE = re.compile(r"[\u0980-\u09FF]")


def looks_likely_german_text(text: str) -> bool:
    """Fast deterministic check that resists quoted titles and foreign proper nouns."""
    if not text or not text.strip():
        return False
    without_quotes = _QUOTED_SPAN_RE.sub(" ", text)
    unquoted_tokens = [m.group(0).lower() for m in _WORD_RE.finditer(without_quotes)]
    sample = without_quotes if len(unquoted_tokens) >= 4 else text
    tokens = [m.group(0).lower() for m in _WORD_RE.finditer(sample)]
    if not tokens:
        return any(ch in _UMLAUT_CHARS for ch in sample)

    de_hits = sum(1 for tok in tokens if tok in _GERMAN_MARKERS)
    en_hits = sum(1 for tok in tokens if tok in _ENGLISH_MARKERS)
    umlaut_tokens = sum(1 for tok in tokens if any(ch in _UMLAUT_CHARS for ch in tok))

    if en_hits >= 2 and en_hits > de_hits + umlaut_tokens:
        return False
    if umlaut_tokens > 0 and en_hits == 0:
        return True
    if umlaut_tokens > 0 and de_hits >= 1 and (de_hits + umlaut_tokens) > en_hits:
        return True
    return de_hits >= 2 and de_hits > en_hits and (de_hits / len(tokens)) >= 0.16


def _score_language(tokens: list[str], lang: LanguageCode) -> float:
    if lang == LanguageCode.EN:
        return float(sum(1 for tok in tokens if tok in _ENGLISH_MARKERS))
    if lang == LanguageCode.DE:
        hits = sum(1 for tok in tokens if tok in _GERMAN_MARKERS)
        diac = sum(1 for tok in tokens if any(ch in _UMLAUT_CHARS for ch in tok))
        return hits + diac * 1.25
    entry = _EXTRA_LANG_MARKERS.get(lang)
    if not entry:
        return 0.0
    markers, chars = entry
    hits = sum(1 for tok in tokens if tok in markers)
    diac = sum(1 for tok in tokens if any(ch in chars for ch in tok))
    return hits + diac * 1.25


def detect_language_from_pair(
    text: str,
    language_pair: tuple[LanguageCode, LanguageCode] | None = None,
) -> LanguageCode | None:
    """Detect which language of `language_pair` a draft is written in (or None if ambiguous)."""
    p1, p2 = normalize_language_pair(language_pair)
    if not text or not text.strip():
        return None
    if LanguageCode.BN in (p1, p2):
        has_bn = bool(_BENGALI_CHAR_RE.search(text))
        if has_bn:
            return LanguageCode.BN
        return p2 if p1 == LanguageCode.BN else p1
    if {p1, p2} == {LanguageCode.EN, LanguageCode.DE}:
        return LanguageCode.DE if looks_likely_german_text(text) else LanguageCode.EN
    without_quotes = _QUOTED_SPAN_RE.sub(" ", text)
    unquoted = [m.group(0).lower() for m in _WORD_RE.finditer(without_quotes)]
    sample = without_quotes if len(unquoted) >= 4 else text
    tokens = [m.group(0).lower() for m in _WORD_RE.finditer(sample)]
    if not tokens:
        return None
    s1 = _score_language(tokens, p1)
    s2 = _score_language(tokens, p2)
    if s1 == s2 == 0:
        return None
    return p1 if s1 >= s2 else p2


def resolve_translation_target(
    text: str | None,
    language: LanguageCode,
    language_pair: tuple[LanguageCode, LanguageCode] | None = None,
) -> LanguageCode:
    """Resolve explicit target language when mode=translate and language=auto."""
    if language != LanguageCode.AUTO:
        return language
    p1, p2 = normalize_language_pair(language_pair)
    if text:
        detected = detect_language_from_pair(text, (p1, p2))
        if detected == p1:
            return p2
        if detected == p2:
            return p1
    return LanguageCode.AUTO


def resolve_editing_language(
    text: str | None,
    language: LanguageCode,
    language_pair: tuple[LanguageCode, LanguageCode] | None = None,
) -> LanguageCode:
    """Resolve explicit editing language when language=auto so small LLMs never drift."""
    if language != LanguageCode.AUTO:
        return language
    p1, p2 = normalize_language_pair(language_pair)
    if text:
        detected = detect_language_from_pair(text, (p1, p2))
        if detected is not None:
            return detected
    return LanguageCode.AUTO

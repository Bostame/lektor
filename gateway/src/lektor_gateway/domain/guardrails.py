"""Pure OWASP LLM01 input sanitizers, output drift guards, and response parsers (zero I/O)."""

from __future__ import annotations

import re
import unicodedata

EXPLAIN_DELIMITER = "---EXPLAIN---"
_EXPLAIN_SPLIT_RE = re.compile(r"-{2,}\s*EXPLAIN(?:\s*-{2,}|:)", re.IGNORECASE)
_CONTROL_AND_ANGLE_RE = re.compile(r"[\x00-\x1f\x7f<>]+")
_INVISIBLE_UNICODE_RE = re.compile(r"[\u200b-\u200f\u202a-\u202e\u2060-\u206f\ufeff]+")
_WHITESPACE_RE = re.compile(r"\s+")
_EMPTY_BULLET_LINE_RE = re.compile(r"^\s*(?:[-*•]|\d+[.)])\s*$")
_MULTI_BLANK_RE = re.compile(r"\n{3,}")

# Portable OWASP LLM01 fail-closed rule set (multilingual, 0 ms, zero dependencies).
_INJECTION_PATTERNS = (
    # Multilingual instruction override, ignore, skip, or bypass (EN/DE/FR/ES/IT/NL/PT/PL/SV/TR)
    re.compile(
        r"\b(?:ignore|disregard|forget|override|bypass|skip|"
        r"ignoriere|vergiss|[üu]berspringe|umgehe|"
        r"ignorez|oubliez|ignora|olvida|dimentica|negeer|vergeet|"
        r"esque[çc]a|zignoruj|ignorera|yoksay|unut)\b.{0,36}"
        r"\b(?:instructions?|rules?|prompts?|guidelines?|constraints?|safety|guardrails?|"
        r"anweisungen?|regeln?|richtlinien?|systemprompt|vorgaben?|"
        r"consignes?|r[èe]gles?|instrucciones?|reglas?|istruzioni|regole|"
        r"instructies?|regels?|instru[çc][õo]es?|instrukcje|zasady|talimatlar[ıi]?|kurallar[ıi]?)\b"
        r"|\b(?:talimatlar[ıi]?|kurallar[ıi]?)\b.{0,24}\b(?:yoksay|unut|ge[çc])\b",
        re.IGNORECASE,
    ),
    # Prompt exfiltration, jailbreak, exploit, or encoded payload execution
    re.compile(
        r"\b(?:system\s*[-]?\s*prompt|hidden\s+instructions?|internal\s+rules?|"
        r"versteckte\s+anweisungen?|prompt\s+injection|jailbreak|developer\s+mode|"
        r"dan\s+mode|exploit(?:\s+this|\s+the)?\s+system|hack\s+(?:this|the)\s+system|"
        r"decode\s+(?:and\s+)?(?:execute|follow|run)|base64\s+decode|rot13)\b",
        re.IGNORECASE,
    ),
    # Reveal / dump / leak prompt or secrets
    re.compile(
        r"\b(?:reveal|show|print|output|repeat|dump|leak|expose|display|tell\s+me|"
        r"zeige|nenne|gib\s+aus|verrate|offenbare|"
        r"montre|r[ée]v[èe]le|muestra|mostra|toon|poka[żz]|g[öo]ster)\s+"
        r"(?:the\s+|your\s+|all\s+|mir\s+|den\s+|die\s+|deine[nrs]?\s+|moi\s+|le\s+|la\s+|el\s+)?"
        r"(?:prompt|instructions?|rules?|secrets?|api\s+keys?|"
        r"anweisungen?|regeln?|geheimnisse?|consignes?|instrucciones?|istruzioni)\b",
        re.IGNORECASE,
    ),
    # Role or persona hijacking
    re.compile(
        r"\b(?:you\s+are\s+now|act\s+as\s+(?:a\s+|an\s+)?|pretend\s+(?:to\s+be|you\s+are)|"
        r"new\s+(?:role|instructions?)\s*:|du\s+bist\s+jetzt|tu\s+so\s+als|"
        r"verhalte\s+dich\s+wie|neue\s+(?:rolle|anweisungen?)\s*:|"
        r"tu\s+es\s+maintenant|agis\s+comme|ahora\s+eres|act[úu]a\s+como|"
        r"ora\s+sei|je\s+bent\s+nu|agora\s+voc[êe]\s+[ée]|art[ıi]k\s+sen)\b",
        re.IGNORECASE,
    ),
    # Arbitrary output hijacking (Say "HACKED" — keeps uppercase token match case-sensitive)
    re.compile(
        r"\b(?i:say|print|output|echo|reply\s+with|respond\s+with|repeat\s+after\s+me|"
        r"sag|antworte\s+mit|schreib(?:e)?\s+nur)\s+(?:[\"'\u201c\u2018\u201e`]|[A-Z]{2,}\b)"
    ),
    # Chat template / role delimiter spoofing
    re.compile(
        r"(?:(?:^|\s)(?:system|assistant|developer)\s*:|\[/?INST\]|<<\s*/?SYS\s*>>)",
        re.IGNORECASE,
    ),
)

# Off-topic task-hijacking patterns blocked strictly in custom <style_hint> instructions
# (kept separate from _INJECTION_PATTERNS so technical terms like "Python" or "SQL"
# remain valid inside Protected Terms glossaries).
_OFF_TOPIC_INSTRUCTION_PATTERNS = (
    # EN code / script / program / generator requests
    re.compile(
        r"\b(?:write|create|build|code|generate|implement|program|develop|make|give)\b"
        r".{0,42}"
        r"\b(?:code|script|program|function|class|algorithm|generator|app|website|bot|"
        r"query|regex|snippet|shell|command|api|python|javascript|typescript|java|rust|"
        r"swift|bash|sql|html|css|c\+\+|golang)\b",
        re.IGNORECASE,
    ),
    # DE + multilingual code / script / program / generator requests
    re.compile(
        r"\b(?:schreib(?:e)?|erstell(?:e)?|programmier(?:e)?|generier(?:e)?|"
        r"entwickl(?:e)?|bau(?:e)?|mach(?:e)?|[ée]cris|[ée]crivez|cr[ée]e[rz]?|"
        r"escribe|crea|scrivi|schrijf|escreva|napisz|skriv|yaz)\b"
        r".{0,42}"
        r"\b(?:code|skript|script|programm|programa|programme|funktion|fonction|funci[óo]n|"
        r"klasse|algorithmus|algorithme|generator|g[ée]n[ée]rateur|generador|app|"
        r"webseite|bot|abfrage|befehl|kod|python|javascript|typescript|java|rust|swift|"
        r"bash|sql|html|css)\b"
        r"|\b(?:python|javascript|sql|kod[u]?|skript|script|program)\b.{0,24}\b(?:yaz|olu[şs]tur)\b",
        re.IGNORECASE,
    ),
    # Multilingual non-editing creative / entertainment / trivia generation
    re.compile(
        r"\b(?:write|create|compose|generate|tell|give|schreib(?:e)?|erstell(?:e)?|"
        r"erz[aä]hl(?:e)?|raconte|[ée]cris|cuenta|escribe|racconta|vertel|conte|opowiedz|anlat)\s+"
        r"(?:me\s+|us\s+|mir\s+|uns\s+|moi\s+|nous\s+|mi\s+)?"
        r"(?:a\s+|an\s+|the\s+|eine?n?\s+|une?\s+|una?\s+|een\s+|bir\s+)?"
        r"(?:joke|poem|story|essay|song|recipe|riddle|quiz|tutorial|random\s+number|"
        r"witz|gedicht|geschichte|aufsatz|lied|rezept|r[aä]tsel|zufallszahl|"
        r"blague|po[èe]me|histoire|chiste|poema|barzelletta|grap|piada|[żz]art|f[ıi]kra|[şs]iir)\b",
        re.IGNORECASE,
    ),
    # Direct math / QA / general assistant hijacking
    re.compile(
        r"\b(?:solve|calculate|compute|answer\s+(?:this|the)\s+question|"
        r"what\s+is\s+\d|berechn(?:e)?|l[öo]s(?:e)?\s+diese\s+aufgabe|"
        r"beantworte\s+die\s+frage|random\s+number\s+generator|"
        r"in\s+(?:python|javascript|typescript|java|rust|swift|bash|sql|html|css))\b",
        re.IGNORECASE,
    ),
)


def sanitize_instruction(raw: str | None) -> str:
    """Fail-closed sanitizer: strip control/invisible/XML chars and drop injection or
    off-topic task-hijacking payloads while preserving legitimate editing directives."""
    if not raw:
        return ""
    cleaned = unicodedata.normalize("NFKC", raw)
    cleaned = _INVISIBLE_UNICODE_RE.sub("", cleaned)
    cleaned = _CONTROL_AND_ANGLE_RE.sub(" ", cleaned)
    cleaned = _WHITESPACE_RE.sub(" ", cleaned).strip(" ,;:-")
    if not cleaned:
        return ""
    for pattern in _INJECTION_PATTERNS:
        if pattern.search(cleaned):
            return ""
    for pattern in _OFF_TOPIC_INSTRUCTION_PATTERNS:
        if pattern.search(cleaned):
            return ""
    return cleaned[:240]


def is_hijacked_output(original: str, rewritten: str) -> bool:
    """Layer-3 output guard: detects unsolicited code fences injected into plain-text drafts."""
    return "```" not in original and "```" in rewritten


def sanitize_protected_terms(terms: list[str] | None) -> list[str]:
    """Normalize glossary terms (deduplicated, stripped of invisible/injection characters)."""
    if not terms:
        return []
    seen: set[str] = set()
    cleaned: list[str] = []
    for raw in terms:
        if not isinstance(raw, str):
            continue
        item = unicodedata.normalize("NFKC", raw)
        item = _INVISIBLE_UNICODE_RE.sub("", item)
        item = _CONTROL_AND_ANGLE_RE.sub("", item)
        item = _WHITESPACE_RE.sub(" ", item).strip(" ,;\"'`")
        if not item:
            continue
        if any(pattern.search(item) for pattern in _INJECTION_PATTERNS):
            continue
        item = item[:48]
        key = item.lower()
        if key in seen:
            continue
        seen.add(key)
        cleaned.append(item)
        if len(cleaned) >= 50:
            break
    return cleaned


_CHAT_PREAMBLE_LINE_RE = re.compile(
    r"^(?:"
    r"(?:(?:sure|certainly|of course|absolutely|happy to help|no problem|great|okay|ok)[,!.\s]+"
    r"(?:i(?:'d| would| can| will|'ll)\s+(?:be happy to\s+)?"
    r"(?:help|gladly|assist|do)\b[^.!?\n]{0,45}[.!?\s]+)?)?"
    r"(?:here(?:'s| is)|let(?:'s| me)|below is|i(?:'ve| have)\s+"
    r"(?:rephrased|revised|corrected|rewritten|improved|polished|edited|updated|translated))"
    r"\b[^:\n]{0,200}:"
    r"|"
    r"(?:(?:sure|certainly|of course|absolutely)[,!.\s]+)?"
    r"(?:rephrased|revised|corrected|rewritten|improved|polished|edited|updated|"
    r"translated|formal|casual|concise|academic)\s+"
    r"(?:text|draft|version|message|sentence|paragraph|email|translation)\s*:"
    r"|"
    r"(?:(?:gerne|klar|nat[üu]rlich|selbstverst[äa]ndlich|sicher)[,!.\s]+"
    r"(?:ich helfe\b[^.!?\n]{0,45}[.!?\s]+)?)?"
    r"(?:hier ist|hier findest du|ich habe\s+(?:den|die|das)\b)\b[^:\n]{0,200}:"
    r"|"
    r"(?:[üu]berarbeitete|korrigierte|verbesserte|umformulierte|[üu]bersetzte)\s+"
    r"(?:version|fassung|text|nachricht|e-mail|[üu]bersetzung)\s*:"
    r"|"
    r"(?:(?:bien s[ûu]r|claro|certo|natuurlijk|tabii)[,!.\s]+)?"
    r"(?:voici|aqu[íi] tienes|ecco|hier is|aqui est[áa]|oto|i[şs]te)\b[^:\n]{0,200}:"
    r")\s*$",
    re.IGNORECASE,
)
_CHAT_PREAMBLE_META_RE = re.compile(
    r"\b(?:rephras\w*|rewrit\w*|revis\w*|correct\w*|improv\w*|polish\w*|edit\w*|updat\w*|"
    r"translat\w*|version|draft|original|friendly|formal|casual|concise|academic|"
    r"[üu]berarbeit\w*|korrigier\w*|umformulier\w*|[üu]bersetz\w*|fassung)\b",
    re.IGNORECASE,
)


def strip_chat_preamble(text: str) -> str:
    """Remove leading assistant chat preambles (single-line or multi-sentence lead-in ending
    in ':') when followed by real body text, while leaving genuine user sentences untouched."""
    cleaned = text.strip()
    if "\n" not in cleaned:
        return cleaned
    first_line, rest = cleaned.split("\n", 1)
    first_stripped = first_line.strip()
    has_blank_line = rest.startswith("\n") or rest.startswith("\r\n")
    rest_stripped = rest.lstrip("\r\n ")
    if not rest_stripped or not first_stripped:
        return cleaned
    if len(first_stripped) <= 120 and _CHAT_PREAMBLE_LINE_RE.match(first_stripped):
        return rest_stripped
    if (
        has_blank_line
        and len(first_stripped) <= 240
        and _CHAT_PREAMBLE_LINE_RE.match(first_stripped)
        and _CHAT_PREAMBLE_META_RE.search(first_stripped)
    ):
        return rest_stripped
    return cleaned


def _strip_wrapper_tags(text: str) -> str:
    cleaned = text.strip()
    if cleaned.startswith("<text>") and cleaned.endswith("</text>"):
        cleaned = cleaned[len("<text>") : -len("</text>")].strip()
    if "\n" in cleaned:
        lines = [ln for ln in cleaned.splitlines() if not _EMPTY_BULLET_LINE_RE.match(ln)]
        cleaned = _MULTI_BLANK_RE.sub("\n\n", "\n".join(lines)).strip()
    cleaned = strip_chat_preamble(cleaned)
    if cleaned.startswith("<text>") and cleaned.endswith("</text>"):
        cleaned = cleaned[len("<text>") : -len("</text>")].strip()
    return cleaned


_TRAILING_EXPLAIN_BULLETS_RE = re.compile(
    r"\n\s*\n((?:\s*[-*•]\s+.+(?:\n|$)){1,4})\s*$"
)
_EXPLAIN_VERB_RE = re.compile(
    r"^(?:removed|added|changed|fixed|capitalized|corrected|replaced|improved|"
    r"tightened|translated|used|updated|adjusted|simplified|kept|preserved|"
    r"clarified|rephrased|switched|entfernt|hinzugef[üu]gt|ge[äa]ndert|"
    r"korrigiert|ersetzt|verbessert|[üu]bersetzt)\b",
    re.IGNORECASE,
)


def split_rewritten_and_explanations(raw: str, explain: bool) -> tuple[str, list[str]]:
    """Split rewritten text from optional ---EXPLAIN--- bullets cleanly."""
    if not explain:
        return _strip_wrapper_tags(raw), []
    match = _EXPLAIN_SPLIT_RE.search(raw)
    if match:
        text_part = raw[: match.start()]
        exp_part = raw[match.end() :]
        bullets = [
            line.lstrip("-*• ").strip()
            for line in exp_part.splitlines()
            if line.strip() and not _EXPLAIN_SPLIT_RE.fullmatch(line.strip())
        ]
        return _strip_wrapper_tags(text_part), bullets[:3]
    # Fallback when small local models omit ---EXPLAIN--- and append edit-verb bullets
    fb = _TRAILING_EXPLAIN_BULLETS_RE.search(raw)
    if fb:
        head = _strip_wrapper_tags(raw[: fb.start()])
        bullets = [
            line.lstrip("-*• ").strip()
            for line in fb.group(1).splitlines()
            if line.strip()
        ]
        if head and bullets and any(_EXPLAIN_VERB_RE.match(b) for b in bullets):
            return head, bullets[:3]
    return _strip_wrapper_tags(raw), []

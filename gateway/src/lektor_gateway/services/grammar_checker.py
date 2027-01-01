import asyncio
import json
import logging
import os
import re
import shutil
import time
from typing import Any, Literal

import httpx

from lektor_gateway.config import Settings
from lektor_gateway.core.errors import InputTooLongError
from lektor_gateway.domain.models import CheckRequest, CheckResponse, GrammarHint, LanguageCode
from lektor_gateway.domain.prompts import LANGUAGE_META, looks_likely_german_text

logger = logging.getLogger("lektor_gateway.grammar_checker")

_CANDIDATE_HARPER_PATHS = (
    "/opt/homebrew/bin/harper-cli",
    "/usr/local/bin/harper-cli",
)


_NON_LATIN_SCRIPT_RE = re.compile(r"[\u0980-\u09FF\u0400-\u04FF\u0600-\u06FF\u4E00-\u9FFF]")


def looks_likely_german(text: str) -> bool:
    """Delegate to the hardened quoted-title-aware EN/DE detector."""
    return looks_likely_german_text(text)


def _build_utf16_table(text: str) -> list[int]:
    """Map Python Unicode codepoint index -> UTF-16 code unit offset (for JS & Swift clients)."""
    offsets = [0] * (len(text) + 1)
    running = 0
    for idx, ch in enumerate(text):
        offsets[idx] = running
        running += 2 if ord(ch) > 0xFFFF else 1
    offsets[len(text)] = running
    return offsets


def _strip_quotes(value: str) -> str:
    if len(value) >= 2:
        for left, right in (("“", "”"), ('"', '"'), ("'", "'"), ("`", "`")):
            if value[0] == left and value[-1] == right:
                return value[1:-1]
    return value


def _extract_harper_suggestion(suggestions: list[str], matched: str) -> tuple[str, bool]:
    if not suggestions:
        return "", False
    first = suggestions[0].strip()
    low = first.lower()
    if low.startswith("replace with:"):
        val = _strip_quotes(first[len("replace with:") :].strip())
        if val and val != matched:
            return val, True
    if low.startswith("remove"):
        return "", True
    if low.startswith("insert "):
        ins = _strip_quotes(first[len("insert ") :].strip())
        if ins:
            return matched + ins, True
    return "", False


def parse_harper_json(raw_json: bytes | str, text: str, max_hints: int = 12) -> list[GrammarHint]:
    """Parse structured `harper-cli lint --format json` output into normalized GrammarHints."""
    try:
        reports = json.loads(raw_json)
    except (ValueError, TypeError):
        return []
    if not isinstance(reports, list):
        return []

    utf16 = _build_utf16_table(text)
    hints: list[GrammarHint] = []
    for report in reports:
        for lint in report.get("lints", []):
            if len(hints) >= max_hints:
                break
            span = lint.get("span") or {}
            start = span.get("char_start")
            end = span.get("char_end")
            if not isinstance(start, int) or not isinstance(end, int):
                continue
            if start < 0 or end <= start or end > len(text):
                continue
            original = text[start:end]
            suggestion, fixable = _extract_harper_suggestion(
                lint.get("suggestions") or [],
                original,
            )
            raw_kind = str(lint.get("kind") or "").lower()
            kind: Literal["spelling", "grammar", "style"] = (
                "spelling" if raw_kind == "spelling" else "grammar"
            )
            hints.append(
                GrammarHint(
                    offset=start,
                    length=end - start,
                    utf16_offset=utf16[start],
                    utf16_length=utf16[end] - utf16[start],
                    original=original,
                    suggestion=suggestion,
                    message=str(lint.get("message") or ""),
                    kind=kind,
                    rule=str(lint.get("rule") or ""),
                    is_auto_fixable=fixable,
                )
            )
    return hints


def parse_languagetool_json(
    payload: dict[str, Any],
    text: str,
    max_hints: int = 15,
) -> list[GrammarHint]:
    """Parse LanguageTool `/v2/check` JSON response into normalized GrammarHints."""
    matches = payload.get("matches")
    if not isinstance(matches, list):
        return []

    utf16 = _build_utf16_table(text)
    hints: list[GrammarHint] = []
    for item in matches:
        if len(hints) >= max_hints:
            break
        start = item.get("offset")
        length = item.get("length")
        if not isinstance(start, int) or not isinstance(length, int):
            continue
        end = start + length
        if start < 0 or length <= 0 or end > len(text):
            continue
        original = text[start:end]
        replacements = item.get("replacements") or []
        suggestion = ""
        fixable = False
        if replacements and isinstance(replacements[0], dict):
            val = replacements[0].get("value")
            if isinstance(val, str) and val != original:
                suggestion = val
                fixable = True
        rule_obj = item.get("rule") or {}
        issue_type = str(rule_obj.get("issueType") or "").lower()
        if issue_type in {"misspelling", "typographical"}:
            kind: Literal["spelling", "grammar", "style"] = "spelling"
        elif issue_type == "style":
            kind = "style"
        else:
            kind = "grammar"
        hints.append(
            GrammarHint(
                offset=start,
                length=length,
                utf16_offset=utf16[start],
                utf16_length=utf16[end] - utf16[start],
                original=original,
                suggestion=suggestion,
                message=str(item.get("shortMessage") or item.get("message") or ""),
                kind=kind,
                rule=str(rule_obj.get("id") or ""),
                is_auto_fixable=fixable,
            )
        )
    return hints


def find_harper_binary() -> str | None:
    found = shutil.which("harper-cli")
    if found:
        return found
    for path in _CANDIDATE_HARPER_PATHS:
        if os.path.isfile(path) and os.access(path, os.X_OK):
            return path
    return None


class GrammarCheckService:
    """Optional offline Tier-2 grammar checker (LanguageTool EN+DE and/or local Harper EN)."""

    def __init__(self, settings: Settings, http_client: httpx.AsyncClient | None = None) -> None:
        self._settings = settings
        self._owns_client = http_client is None
        self._client = http_client or httpx.AsyncClient(
            follow_redirects=False,
            timeout=httpx.Timeout(settings.languagetool_timeout_seconds, connect=1.0),
        )
        self._harper_bin = find_harper_binary() if settings.enable_harper else None
        self._harper_sem = asyncio.Semaphore(2)

    async def close(self) -> None:
        if self._owns_client:
            await self._client.aclose()

    async def check(self, req: CheckRequest) -> CheckResponse:
        if len(req.text) > self._settings.max_input_chars:
            raise InputTooLongError(self._settings.max_input_chars)

        started = time.perf_counter()
        ignored_lower = {t.strip().lower() for t in req.protected_terms if t.strip()}

        # 1. Prefer self-hosted LanguageTool when configured (full EN + DE grammar!)
        if self._settings.languagetool_url:
            lt_hints = await self._check_languagetool(req.text, req.language)
            if lt_hints is not None:
                if ignored_lower:
                    lt_hints = [
                        h for h in lt_hints if h.original.strip().lower() not in ignored_lower
                    ]
                latency_ms = int((time.perf_counter() - started) * 1000)
                logger.info(
                    "grammar_check",
                    extra={
                        "extra_fields": {
                            "engine": "languagetool",
                            "language": req.language.value,
                            "input_chars": len(req.text),
                            "hint_count": len(lt_hints),
                            "latency_ms": latency_ms,
                        }
                    },
                )
                return CheckResponse(engine="languagetool", hints=lt_hints, latency_ms=latency_ms)

        # 2. Fallback to local `harper-cli` when installed (fast offline English grammar)
        if (
            self._harper_bin
            and req.language in (LanguageCode.EN, LanguageCode.AUTO)
            and (
                req.language == LanguageCode.EN
                or (
                    not looks_likely_german(req.text)
                    and not _NON_LATIN_SCRIPT_RE.search(req.text)
                )
            )
        ):
            harper_hints = await self._check_harper(req.text)
            if ignored_lower:
                harper_hints = [
                    h for h in harper_hints if h.original.strip().lower() not in ignored_lower
                ]
            latency_ms = int((time.perf_counter() - started) * 1000)
            logger.info(
                "grammar_check",
                extra={
                    "extra_fields": {
                        "engine": "harper",
                        "language": req.language.value,
                        "input_chars": len(req.text),
                        "hint_count": len(harper_hints),
                        "latency_ms": latency_ms,
                    }
                },
            )
            return CheckResponse(engine="harper", hints=harper_hints, latency_ms=latency_ms)

        latency_ms = int((time.perf_counter() - started) * 1000)
        return CheckResponse(engine="none", hints=[], latency_ms=latency_ms)

    async def _check_languagetool(
        self,
        text: str,
        language: LanguageCode,
    ) -> list[GrammarHint] | None:
        base = (self._settings.languagetool_url or "").rstrip("/")
        if language != LanguageCode.AUTO and not LANGUAGE_META[language].lt_code:
            return None
        lt_lang = (
            "auto"
            if language == LanguageCode.AUTO
            else (LANGUAGE_META[language].lt_code or "auto")
        )
        try:
            resp = await self._client.post(
                f"{base}/v2/check",
                data={"text": text, "language": lt_lang},
            )
            resp.raise_for_status()
            return parse_languagetool_json(resp.json(), text)
        except Exception:
            # Never break typing if optional LanguageTool container is stopped
            logger.warning("languagetool_unreachable")
            return None

    async def _check_harper(self, text: str) -> list[GrammarHint]:
        assert self._harper_bin is not None
        async with self._harper_sem:
            proc: asyncio.subprocess.Process | None = None
            try:
                proc = await asyncio.create_subprocess_exec(
                    self._harper_bin,
                    "lint",
                    "--format",
                    "json",
                    "--quiet",
                    stdin=asyncio.subprocess.PIPE,
                    stdout=asyncio.subprocess.PIPE,
                    stderr=asyncio.subprocess.DEVNULL,
                )
                stdout, _ = await asyncio.wait_for(
                    proc.communicate(input=text.encode("utf-8")),
                    timeout=3.0,
                )
                return parse_harper_json(stdout, text)
            except (TimeoutError, Exception):
                return []
            finally:
                if proc is not None and proc.returncode is None:
                    try:
                        proc.kill()
                    except ProcessLookupError:
                        pass
                    await proc.wait()

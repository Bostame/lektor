import plistlib
import re
from collections.abc import AsyncIterator
from typing import Annotated

from fastapi import APIRouter, Depends, Query, Request
from fastapi.responses import PlainTextResponse, StreamingResponse

from lektor_gateway.api.deps import get_rewrite_service, verify_api_key
from lektor_gateway.domain.models import (
    FormalityLevel,
    LanguageCode,
    LanguageInfo,
    ModeInfo,
    ProviderInfo,
    RewriteMode,
    RewriteRequest,
    RewriteResponse,
)
from lektor_gateway.domain.prompts import LANGUAGE_META, list_mode_info
from lektor_gateway.services.rewriter import RewriteService

router = APIRouter(prefix="/v1", tags=["rewrite"], dependencies=[Depends(verify_api_key)])


@router.get("/modes", response_model=list[ModeInfo])
async def get_modes() -> list[ModeInfo]:
    """List supported rewrite modes for client UI menus."""
    return list_mode_info()


@router.get("/languages", response_model=list[LanguageInfo])
async def get_languages() -> list[LanguageInfo]:
    """Single source of truth for supported languages & engine capabilities across clients."""
    return [
        LanguageInfo(
            code=meta.code,
            name=meta.name,
            native_name=meta.native_name or meta.name,
            supports_deepl=bool(meta.deepl_target),
            deepl_supports_formality=meta.deepl_supports_formality,
            supports_languagetool=bool(meta.lt_code),
            supports_harper=meta.supports_harper,
        )
        for meta in LANGUAGE_META.values()
    ]


@router.get("/providers", response_model=list[ProviderInfo])
async def get_providers(
    service: Annotated[RewriteService, Depends(get_rewrite_service)],
) -> list[ProviderInfo]:
    """List configured AI providers (self-hosted, gemini, openai, claude, mistral, deepl)."""
    return service.list_providers()


@router.post("/rewrite", response_model=RewriteResponse)
async def rewrite_json(
    payload: RewriteRequest,
    service: Annotated[RewriteService, Depends(get_rewrite_service)],
) -> RewriteResponse:
    """Rewrite text and return structured JSON with word-level diffs."""
    return await service.rewrite(payload)


@router.get("/routing")
async def get_routing(
    service: Annotated[RewriteService, Depends(get_rewrite_service)],
) -> dict[str, str | None]:
    """Expose non-secret active server-side Per-Action Routing for /app PWA settings."""
    s = service._settings
    return {
        "default_provider": service._registry.default_id,
        "fix_provider": s.fix_provider,
        "rewrite_provider": s.rewrite_provider,
        "translate_provider": s.translate_provider,
    }


@router.post("/rewrite/stream")
async def rewrite_stream(
    request: Request,
    payload: RewriteRequest,
    service: Annotated[RewriteService, Depends(get_rewrite_service)],
) -> StreamingResponse:
    """Stream rewritten tokens via Server-Sent Events for low time-to-first-token UX."""
    service.validate_stream_request(payload)

    async def _cancellable_stream() -> AsyncIterator[str]:
        gen = service.rewrite_stream(payload)
        try:
            async for frame in gen:
                if await request.is_disconnected():
                    return
                yield frame
        finally:
            await gen.aclose()

    return StreamingResponse(
        _cancellable_stream(),
        media_type="text/event-stream",
        headers={"Cache-Control": "no-cache", "X-Accel-Buffering": "no"},
    )


_BINARY_PREFIXES = (
    b"\x89PNG\r\n\x1a\n",  # PNG
    b"\xff\xd8\xff",  # JPEG
    b"GIF87a",
    b"GIF89a",
    b"%PDF-",
    b"PK\x03\x04",  # ZIP / Office
    b"RIFF",  # WebP / WAV
)

_RTF_SKIP_DESTINATIONS = frozenset(
    {
        "fonttbl",
        "colortbl",
        "stylesheet",
        "info",
        "pict",
        "object",
        "header",
        "footer",
        "headerl",
        "headerr",
        "headerf",
        "footerl",
        "footerr",
        "footerf",
        "listtable",
        "listoverridetable",
        "expandedcolortbl",
    }
)


def _is_clean_text(text: str) -> bool:
    """Return True when decoded text contains no NULs and is overwhelmingly printable."""
    if not text or "\x00" in text or not text.strip():
        return False
    printable = sum(1 for ch in text if ch.isprintable() or ch in "\r\n\t")
    return (printable / len(text)) >= 0.90


def _extract_text_from_bplist(raw: bytes) -> str | None:
    """Extract plain text from Apple binary plist pasteboards (iOS Live Text / Rich Text)."""
    try:
        obj = plistlib.loads(raw)
    except Exception:
        return None
    if isinstance(obj, str):
        return obj if _is_clean_text(obj) else None
    if isinstance(obj, list) and all(isinstance(x, str) for x in obj):
        joined = "\n".join(x for x in obj if x.strip())
        return joined if _is_clean_text(joined) else None
    if isinstance(obj, dict):
        # NSKeyedArchiver (NSAttributedString / NSMutableAttributedString from iOS Live Text)
        objects = obj.get("$objects")
        if isinstance(objects, list):
            for entry in objects:
                if isinstance(entry, dict):
                    for key in ("NS.string", "NSString"):
                        val = entry.get(key)
                        if isinstance(val, str) and _is_clean_text(val):
                            return val
                        if isinstance(val, plistlib.UID):
                            idx = val.data
                            if 0 <= idx < len(objects) and isinstance(objects[idx], str):
                                candidate = objects[idx]
                                if _is_clean_text(candidate):
                                    return candidate
        direct = obj.get("NS.string") or obj.get("NSString")
        if isinstance(direct, str) and _is_clean_text(direct):
            return direct
    return None


def _strip_rtf(rtf: str) -> str:
    """Minimal stdlib RTF-to-plain-text extractor for iOS Rich Text / Live Text pasteboards."""
    out: list[str] = []
    stack: list[tuple[int, bool]] = []
    ucskip = 1
    curskip = 0
    ignorable = False
    i = 0
    n = len(rtf)
    while i < n:
        ch = rtf[i]
        if ch == "{":
            stack.append((ucskip, ignorable))
            i += 1
        elif ch == "}":
            if stack:
                ucskip, ignorable = stack.pop()
            curskip = 0
            i += 1
        elif ch == "\\":
            i += 1
            if i >= n:
                break
            nxt = rtf[i]
            if nxt in ("\\", "{", "}"):
                if not ignorable and curskip == 0:
                    out.append(nxt)
                elif curskip > 0:
                    curskip -= 1
                i += 1
            elif nxt == "*":
                ignorable = True
                i += 1
            elif nxt == "~":
                if not ignorable:
                    out.append(" ")
                i += 1
            elif nxt in ("\r", "\n"):
                if not ignorable:
                    out.append("\n")
                i += 1
            elif nxt == "'" and i + 2 < n:
                hex_part = rtf[i + 1 : i + 3]
                if not ignorable and curskip == 0:
                    try:
                        out.append(bytes.fromhex(hex_part).decode("cp1252"))
                    except ValueError:
                        pass
                elif curskip > 0:
                    curskip -= 1
                i += 3
            elif nxt.isalpha():
                start = i
                while i < n and rtf[i].isalpha():
                    i += 1
                word = rtf[start:i]
                num_start = i
                if i < n and rtf[i] == "-":
                    i += 1
                while i < n and rtf[i].isdigit():
                    i += 1
                arg = rtf[num_start:i]
                if i < n and rtf[i] == " ":
                    i += 1
                if word in _RTF_SKIP_DESTINATIONS:
                    ignorable = True
                elif word == "uc" and arg:
                    try:
                        ucskip = max(0, int(arg))
                    except ValueError:
                        pass
                elif word == "u" and arg:
                    if not ignorable:
                        try:
                            code = int(arg)
                            if code < 0:
                                code += 65536
                            out.append(chr(code))
                        except (ValueError, OverflowError):
                            pass
                    curskip = ucskip
                elif not ignorable:
                    if word in ("par", "line"):
                        out.append("\n")
                    elif word == "tab":
                        out.append("\t")
            else:
                i += 1
        elif ch in ("\r", "\n"):
            i += 1
        else:
            if curskip > 0:
                curskip -= 1
            elif not ignorable:
                out.append(ch)
            i += 1
    return re.sub(r"\n{3,}", "\n\n", "".join(out)).strip()


def _try_decode_bomless_utf16(raw: bytes) -> str | None:
    """Decode BOM-less UTF-16LE / UTF-16BE text commonly emitted by iOS Live Text pasteboards."""
    if len(raw) < 2 or len(raw) % 2 != 0 or b"\x00" not in raw:
        return None
    half = len(raw) // 2
    odd_null_ratio = raw[1::2].count(0) / half
    even_null_ratio = raw[0::2].count(0) / half
    encoding: str | None = None
    if odd_null_ratio >= 0.4 and even_null_ratio < 0.1:
        encoding = "utf-16-le"
    elif even_null_ratio >= 0.4 and odd_null_ratio < 0.1:
        encoding = "utf-16-be"
    if not encoding:
        return None
    try:
        text = raw.decode(encoding)
    except UnicodeDecodeError:
        return None
    return text if _is_clean_text(text) else None


def _decode_plain_body(raw: bytes) -> tuple[str | None, str | None]:
    """Decode raw bytes from iOS Shortcuts safely, rejecting images/binary files cleanly."""
    if not raw:
        return None, "Clipboard is empty — copy text first."
    if raw.startswith(_BINARY_PREFIXES) or (len(raw) >= 12 and raw[4:8] == b"ftyp"):
        return None, "Clipboard contains an image or file — copy text first."
    # Apple binary plist (iOS Live Text / NSAttributedString clipboard payloads)
    if raw.startswith(b"bplist00"):
        extracted = _extract_text_from_bplist(raw)
        if extracted is not None:
            return extracted, None
        return None, "Clipboard contains binary data — copy text first."
    # BOM-less UTF-16LE / UTF-16BE (emitted by iOS Live Text / rich pasteboards)
    utf16_text = _try_decode_bomless_utf16(raw)
    if utf16_text is not None:
        return utf16_text, None
    encodings = (
        ("utf-16",)
        if raw.startswith((b"\xff\xfe", b"\xfe\xff"))
        else ("utf-8-sig", "cp1252")
    )
    for encoding in encodings:
        try:
            text = raw.decode(encoding)
            if "\x00" in text or not _is_clean_text(text):
                if not text.strip():
                    return None, "Clipboard is empty — copy text first."
                return None, "Clipboard contains binary data — copy text first."
            # RTF pasteboard payload (e.g. copied formatted text or Live Text RTF)
            if text.lstrip().startswith("{\\rtf"):
                stripped = _strip_rtf(text)
                if not stripped:
                    return None, "Clipboard is empty — copy text first."
                return stripped, None
            return text, None
        except UnicodeDecodeError:
            continue
    return None, "Clipboard contains unsupported binary data — copy text first."


@router.post("/rewrite/plain", response_class=PlainTextResponse)
async def rewrite_plain(
    request: Request,
    service: Annotated[RewriteService, Depends(get_rewrite_service)],
    mode: Annotated[RewriteMode, Query()] = RewriteMode.FIX_GRAMMAR,
    language: Annotated[LanguageCode, Query()] = LanguageCode.AUTO,
    formality: Annotated[FormalityLevel, Query()] = FormalityLevel.AUTO,
    provider: Annotated[str | None, Query()] = None,
    instruction: Annotated[str | None, Query(max_length=240)] = None,
    pair: Annotated[str | None, Query(max_length=16)] = None,
    preserve_formatting: Annotated[bool, Query()] = True,
) -> PlainTextResponse:
    """Plain-text endpoint optimized for zero-parsing Apple Shortcuts on iPhone."""
    max_bytes = service._settings.max_input_chars * 4 + 4096
    chunks: list[bytes] = []
    total = 0
    async for chunk in request.stream():
        total += len(chunk)
        if total > max_bytes:
            return PlainTextResponse(
                content=(
                    f"Text exceeds maximum allowed length of "
                    f"{service._settings.max_input_chars} characters."
                ),
                status_code=413,
                media_type="text/plain; charset=utf-8",
            )
        chunks.append(chunk)
    raw = b"".join(chunks)
    text, err = _decode_plain_body(raw)
    if err or text is None:
        return PlainTextResponse(
            content=err or "Clipboard is empty — copy text first.",
            status_code=400,
            media_type="text/plain; charset=utf-8",
        )
    parsed_pair: tuple[LanguageCode, LanguageCode] | None = None
    if pair:
        parts = [p.strip().lower() for p in pair.split(",") if p.strip()]
        if len(parts) == 2:
            try:
                parsed_pair = (LanguageCode(parts[0]), LanguageCode(parts[1]))
            except ValueError:
                parsed_pair = None
    result = await service.rewrite(
        RewriteRequest(
            text=text,
            mode=mode,
            language=language,
            language_pair=parsed_pair,
            formality=formality,
            provider=provider,
            instruction=instruction,
            preserve_formatting=preserve_formatting,
        )
    )
    return PlainTextResponse(content=result.rewritten_text, media_type="text/plain; charset=utf-8")

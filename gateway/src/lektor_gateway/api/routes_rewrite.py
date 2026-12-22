from typing import Annotated

from fastapi import APIRouter, Depends, Query, Request
from fastapi.responses import PlainTextResponse, StreamingResponse

from lektor_gateway.api.deps import get_provider_registry, get_rewrite_service, verify_api_key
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
from lektor_gateway.services.llm_client import ProviderRegistry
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
    registry: Annotated[ProviderRegistry, Depends(get_provider_registry)],
    service: Annotated[RewriteService, Depends(get_rewrite_service)],
) -> list[ProviderInfo]:
    """List configured AI providers (self-hosted, gemini, openai, claude, mistral, deepl)."""
    items = registry.list_info()
    deepl_secret = service._settings.deepl_api_key
    deepl_key = deepl_secret.get_secret_value().strip() if deepl_secret else ""
    if deepl_key and not any(p.id == "deepl" for p in items):
        items.append(
            ProviderInfo(
                id="deepl",
                label="DeepL API",
                model="deepl-free" if deepl_key.endswith(":fx") else "deepl-pro",
                is_default=False,
                translate_only=True,
            )
        )
    return items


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
        "default_provider": s.default_provider,
        "fix_provider": s.fix_provider,
        "rewrite_provider": s.rewrite_provider,
        "translate_provider": s.translate_provider,
    }


@router.post("/rewrite/stream")
async def rewrite_stream(
    payload: RewriteRequest,
    service: Annotated[RewriteService, Depends(get_rewrite_service)],
) -> StreamingResponse:
    """Stream rewritten tokens via Server-Sent Events for low time-to-first-token UX."""
    service.validate_stream_request(payload)
    return StreamingResponse(
        service.rewrite_stream(payload),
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


def _decode_plain_body(raw: bytes) -> tuple[str | None, str | None]:
    """Decode raw bytes from iOS Shortcuts safely, rejecting images/binary files cleanly."""
    if not raw:
        return None, "Clipboard is empty — copy text first."
    if raw.startswith(_BINARY_PREFIXES) or (len(raw) >= 12 and raw[4:8] == b"ftyp"):
        return None, "Clipboard contains an image or file — copy text first."
    for encoding in ("utf-8-sig", "utf-16", "cp1252"):
        try:
            text = raw.decode(encoding)
            if "\x00" in text:
                return None, "Clipboard contains binary data — copy text first."
            if not text.strip():
                return None, "Clipboard is empty — copy text first."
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

from typing import Annotated

from fastapi import APIRouter, Body, Depends, Query
from fastapi.responses import PlainTextResponse, StreamingResponse

from lektor_gateway.api.deps import get_provider_registry, get_rewrite_service, verify_api_key
from lektor_gateway.domain.models import (
    FormalityLevel,
    LanguageCode,
    ModeInfo,
    ProviderInfo,
    RewriteMode,
    RewriteRequest,
    RewriteResponse,
)
from lektor_gateway.domain.prompts import list_mode_info
from lektor_gateway.services.llm_client import ProviderRegistry
from lektor_gateway.services.rewriter import RewriteService

router = APIRouter(prefix="/v1", tags=["rewrite"], dependencies=[Depends(verify_api_key)])


@router.get("/modes", response_model=list[ModeInfo])
async def get_modes() -> list[ModeInfo]:
    """List supported rewrite modes for client UI menus."""
    return list_mode_info()


@router.get("/providers", response_model=list[ProviderInfo])
async def get_providers(
    registry: Annotated[ProviderRegistry, Depends(get_provider_registry)],
) -> list[ProviderInfo]:
    """List configured AI providers (homelab, gemini, openai, claude, mistral)."""
    return registry.list_info()


@router.post("/rewrite", response_model=RewriteResponse)
async def rewrite_json(
    payload: RewriteRequest,
    service: Annotated[RewriteService, Depends(get_rewrite_service)],
) -> RewriteResponse:
    """Rewrite text and return structured JSON with word-level diffs."""
    return await service.rewrite(payload)


@router.post("/rewrite/stream")
async def rewrite_stream(
    payload: RewriteRequest,
    service: Annotated[RewriteService, Depends(get_rewrite_service)],
) -> StreamingResponse:
    """Stream rewritten tokens via Server-Sent Events for low time-to-first-token UX."""
    return StreamingResponse(
        service.rewrite_stream(payload),
        media_type="text/event-stream",
        headers={"Cache-Control": "no-cache", "X-Accel-Buffering": "no"},
    )


@router.post("/rewrite/plain", response_class=PlainTextResponse)
async def rewrite_plain(
    text: Annotated[str, Body(media_type="text/plain", min_length=1)],
    service: Annotated[RewriteService, Depends(get_rewrite_service)],
    mode: Annotated[RewriteMode, Query()] = RewriteMode.FIX_GRAMMAR,
    language: Annotated[LanguageCode, Query()] = LanguageCode.AUTO,
    formality: Annotated[FormalityLevel, Query()] = FormalityLevel.AUTO,
    provider: Annotated[str | None, Query()] = None,
    preserve_formatting: Annotated[bool, Query()] = True,
) -> PlainTextResponse:
    """Plain-text endpoint optimized for zero-parsing Apple Shortcuts on iPhone."""
    result = await service.rewrite(
        RewriteRequest(
            text=text,
            mode=mode,
            language=language,
            formality=formality,
            provider=provider,
            preserve_formatting=preserve_formatting,
        )
    )
    return PlainTextResponse(content=result.rewritten_text, media_type="text/plain; charset=utf-8")

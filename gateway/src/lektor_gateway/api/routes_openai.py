import json
import logging
import time
import uuid
from collections.abc import AsyncIterator
from typing import Annotated, Any

from fastapi import APIRouter, Depends, HTTPException, Request, status
from fastapi.responses import StreamingResponse
from pydantic import BaseModel, Field

from lektor_gateway.api.deps import (
    get_app_settings,
    get_provider_registry,
    get_rewrite_service,
    verify_api_key,
)
from lektor_gateway.config import Settings
from lektor_gateway.core.errors import InputTooLongError, UpstreamLLMError
from lektor_gateway.domain.models import (
    FormalityLevel,
    LanguageCode,
    RewriteMode,
    RewriteRequest,
)
from lektor_gateway.services.llm_client import ProviderRegistry, canonical_provider_id
from lektor_gateway.services.rewriter import RewriteService

logger = logging.getLogger("lektor.openai_compat")

router = APIRouter(
    prefix="/v1",
    tags=["openai-compat"],
    dependencies=[Depends(verify_api_key)],
)

# Virtual Lektor writing models exposed to any OpenAI-compatible client (e.g. eM Client, Raycast).
_VIRTUAL_WRITING_MODELS: dict[str, RewriteMode] = {
    "lektor-fix": RewriteMode.FIX_GRAMMAR,
    "lektor-rephrase": RewriteMode.REPHRASE,
    "lektor-clarity": RewriteMode.IMPROVE_CLARITY,
    "lektor-concise": RewriteMode.CONCISE,
    "lektor-formal": RewriteMode.PROFESSIONAL,
    "lektor-casual": RewriteMode.CASUAL,
    "lektor-academic": RewriteMode.ACADEMIC,
    "lektor-translate": RewriteMode.TRANSLATE,
}


class ChatMessage(BaseModel):
    role: str
    content: str | list[dict[str, Any]] | None = ""


class ChatCompletionRequest(BaseModel):
    model: str = Field(default="lektor-fix", min_length=1, max_length=120)
    messages: list[ChatMessage] = Field(min_length=1, max_length=64)
    temperature: float | None = Field(default=None, ge=0.0, le=2.0)
    stream: bool = False


def _flatten_content(content: str | list[dict[str, Any]] | None) -> str:
    if content is None:
        return ""
    if isinstance(content, str):
        return content
    parts: list[str] = []
    for item in content:
        if isinstance(item, dict) and item.get("type") == "text":
            txt = item.get("text")
            if isinstance(txt, str):
                parts.append(txt)
    return "\n".join(parts)


def _extract_prompts(messages: list[ChatMessage]) -> tuple[str, str]:
    """Split OpenAI messages into (system_prompt, user_text) cleanly without logging text."""
    system_parts: list[str] = []
    convo_parts: list[str] = []
    last_user_only = ""
    for msg in messages:
        role = msg.role.strip().lower()
        text = _flatten_content(msg.content).strip()
        if not text:
            continue
        if role in ("system", "developer"):
            system_parts.append(text)
        elif role == "user":
            last_user_only = text
            convo_parts.append(f"User: {text}")
        elif role == "assistant":
            convo_parts.append(f"Assistant: {text}")

    system_prompt = "\n\n".join(system_parts) or "You are a helpful, concise writing assistant."
    if len(convo_parts) == 1 and last_user_only:
        user_text = last_user_only
    else:
        user_text = "\n\n".join(convo_parts)
    return system_prompt, user_text


def _last_user_text(messages: list[ChatMessage]) -> str:
    for msg in reversed(messages):
        if msg.role.strip().lower() == "user":
            txt = _flatten_content(msg.content).strip()
            if txt:
                return txt
    return ""


def _resolve_passthrough_provider(
    requested_model: str, registry: ProviderRegistry
) -> tuple[str | None, bool]:
    """Return (provider_id_or_None_for_default, allow_fallback)."""
    key = requested_model.strip().lower()
    if key in ("lektor-chat", "auto", "default"):
        return None, True
    for info in registry.list_info():
        if info.id.lower() == key or info.model.lower() == key:
            return info.id, False
    return None, True


def _format_completion_json(completion_id: str, model: str, content: str) -> dict[str, Any]:
    return {
        "id": completion_id,
        "object": "chat.completion",
        "created": int(time.time()),
        "model": model,
        "choices": [
            {
                "index": 0,
                "message": {"role": "assistant", "content": content},
                "finish_reason": "stop",
            }
        ],
        "usage": {
            "prompt_tokens": 0,
            "completion_tokens": 0,
            "total_tokens": 0,
        },
    }


def _format_chunk_sse(
    completion_id: str,
    model: str,
    *,
    delta_role: str | None = None,
    delta_content: str | None = None,
    finish_reason: str | None = None,
) -> str:
    delta: dict[str, str] = {}
    if delta_role is not None:
        delta["role"] = delta_role
    if delta_content is not None:
        delta["content"] = delta_content
    payload = {
        "id": completion_id,
        "object": "chat.completion.chunk",
        "created": int(time.time()),
        "model": model,
        "choices": [
            {
                "index": 0,
                "delta": delta,
                "finish_reason": finish_reason,
            }
        ],
    }
    return f"data: {json.dumps(payload, ensure_ascii=False)}\n\n"


@router.get("/models")
async def list_openai_models(
    settings: Annotated[Settings, Depends(get_app_settings)],
    registry: Annotated[ProviderRegistry, Depends(get_provider_registry)],
) -> dict[str, Any]:
    """OpenAI-compatible model catalog for third-party apps (e.g. eM Client, Raycast, IDEs)."""
    created = int(time.time())
    data: list[dict[str, Any]] = [
        {
            "id": model_id,
            "object": "model",
            "created": created,
            "owned_by": "lektor",
        }
        for model_id in _VIRTUAL_WRITING_MODELS
    ]

    if settings.openai_compat_enabled:
        seen = set(_VIRTUAL_WRITING_MODELS)
        data.append(
            {
                "id": "lektor-chat",
                "object": "model",
                "created": created,
                "owned_by": "lektor",
            }
        )
        seen.add("lektor-chat")
        for info in registry.list_info():
            if info.id not in seen:
                seen.add(info.id)
                data.append(
                    {
                        "id": info.id,
                        "object": "model",
                        "created": created,
                        "owned_by": "lektor",
                    }
                )
    return {"object": "list", "data": data}


@router.post("/chat/completions", response_model=None)
async def chat_completions(
    request: Request,
    req: ChatCompletionRequest,
    settings: Annotated[Settings, Depends(get_app_settings)],
    registry: Annotated[ProviderRegistry, Depends(get_provider_registry)],
    rewriter: Annotated[RewriteService, Depends(get_rewrite_service)],
) -> dict[str, Any] | StreamingResponse:
    """OpenAI-compatible chat completions (virtual Lektor modes + opt-in passthrough)."""
    model_key = req.model.strip().lower()
    completion_id = f"chatcmpl-{uuid.uuid4().hex[:24]}"

    # 1. Virtual Lektor writing models (always available when authenticated)
    if model_key in _VIRTUAL_WRITING_MODELS:
        user_text = _last_user_text(req.messages)
        if not user_text:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="At least one non-empty user message is required.",
            )
        if len(user_text) > settings.max_input_chars:
            raise InputTooLongError(settings.max_input_chars)

        rw_req = RewriteRequest(
            text=user_text,
            mode=_VIRTUAL_WRITING_MODELS[model_key],
            language=LanguageCode.AUTO,
            formality=FormalityLevel.AUTO,
            explain=False,
        )
        if req.stream:
            rewriter.validate_stream_request(rw_req)

            async def _virtual_stream() -> AsyncIterator[str]:
                yield _format_chunk_sse(completion_id, req.model, delta_role="assistant")
                gen = rewriter.rewrite_stream(rw_req)
                try:
                    async for raw_sse in gen:
                        if await request.is_disconnected():
                            return
                        if raw_sse.startswith("event: error\n"):
                            err_detail = "Upstream AI provider error."
                            for line in raw_sse.splitlines():
                                if line.startswith("data: "):
                                    try:
                                        err_detail = str(
                                            json.loads(line[6:]).get("detail", err_detail)
                                        )
                                    except ValueError:
                                        pass
                            err_obj = {"error": {"message": err_detail, "type": "upstream_error"}}
                            yield f"data: {json.dumps(err_obj)}\n\n"
                            yield "data: [DONE]\n\n"
                            return
                        if not raw_sse.startswith("event: delta\n"):
                            continue
                        for line in raw_sse.splitlines():
                            if line.startswith("data: "):
                                try:
                                    payload = json.loads(line[6:])
                                except ValueError:
                                    continue
                                chunk_txt = str(payload.get("delta", ""))
                                if chunk_txt:
                                    yield _format_chunk_sse(
                                        completion_id, req.model, delta_content=chunk_txt
                                    )
                finally:
                    await gen.aclose()
                yield _format_chunk_sse(completion_id, req.model, finish_reason="stop")
                yield "data: [DONE]\n\n"

            return StreamingResponse(
                _virtual_stream(),
                media_type="text/event-stream",
                headers={"Cache-Control": "no-cache", "X-Accel-Buffering": "no"},
            )

        res = await rewriter.rewrite(rw_req)
        return _format_completion_json(completion_id, req.model, res.rewritten_text)

    # 2. General OpenAI chat passthrough (opt-in via LEKTOR_OPENAI_COMPAT_ENABLED=true)
    if not settings.openai_compat_enabled:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail=(
                "OpenAI passthrough chat is disabled on this gateway. "
                "Set LEKTOR_OPENAI_COMPAT_ENABLED=true or select a Lektor writing model "
                "(e.g. lektor-fix, lektor-formal, lektor-translate)."
            ),
        )

    system_prompt, user_text = _extract_prompts(req.messages)
    if not user_text:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="At least one non-empty user message is required.",
        )
    total_chars = len(system_prompt) + len(user_text)
    if total_chars > settings.max_input_chars * 2:
        raise InputTooLongError(settings.max_input_chars * 2)

    temperature = req.temperature if req.temperature is not None else 0.3
    provider_id, allow_fallback = _resolve_passthrough_provider(req.model, registry)
    provider = registry.get(provider_id)

    fallback_provider = None
    if allow_fallback and settings.fallback_provider:
        fb_key = canonical_provider_id(settings.fallback_provider.strip().lower())
        has_fb = any(info.id.lower() == fb_key for info in registry.list_info())
        if fb_key != provider.provider_id.lower() and has_fb:
            fallback_provider = registry.get(fb_key)

    if req.stream:

        async def _passthrough_stream() -> AsyncIterator[str]:
            yield _format_chunk_sse(completion_id, req.model, delta_role="assistant")
            active = provider
            emitted = False
            try:
                async for delta in active.stream_complete(system_prompt, user_text, temperature):
                    if await request.is_disconnected():
                        return
                    if delta:
                        emitted = True
                        yield _format_chunk_sse(completion_id, req.model, delta_content=delta)
            except UpstreamLLMError as exc:
                if emitted or fallback_provider is None:
                    err_obj = {"error": {"message": exc.detail, "type": "upstream_error"}}
                    yield f"data: {json.dumps(err_obj)}\n\n"
                    yield "data: [DONE]\n\n"
                    return
                logger.warning(
                    "openai_compat_stream_fallback",
                    extra={
                        "extra_fields": {
                            "from_provider": active.provider_id,
                            "to_provider": fallback_provider.provider_id,
                        }
                    },
                )
                try:
                    async for delta in fallback_provider.stream_complete(
                        system_prompt, user_text, temperature
                    ):
                        if await request.is_disconnected():
                            return
                        if delta:
                            yield _format_chunk_sse(
                                completion_id, req.model, delta_content=delta
                            )
                except UpstreamLLMError as fb_exc:
                    err_obj = {"error": {"message": fb_exc.detail, "type": "upstream_error"}}
                    yield f"data: {json.dumps(err_obj)}\n\n"
                    yield "data: [DONE]\n\n"
                    return
            yield _format_chunk_sse(completion_id, req.model, finish_reason="stop")
            yield "data: [DONE]\n\n"

        return StreamingResponse(
            _passthrough_stream(),
            media_type="text/event-stream",
            headers={"Cache-Control": "no-cache", "X-Accel-Buffering": "no"},
        )

    try:
        output = await provider.complete(system_prompt, user_text, temperature)
    except UpstreamLLMError:
        if fallback_provider is None:
            raise
        logger.warning(
            "openai_compat_fallback",
            extra={
                "extra_fields": {
                    "from_provider": provider.provider_id,
                    "to_provider": fallback_provider.provider_id,
                }
            },
        )
        output = await fallback_provider.complete(system_prompt, user_text, temperature)

    return _format_completion_json(completion_id, req.model, output)

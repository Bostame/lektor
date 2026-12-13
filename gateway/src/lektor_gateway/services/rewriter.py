import json
import logging
import time
from collections.abc import AsyncIterator

from lektor_gateway.config import Settings
from lektor_gateway.core.errors import InputTooLongError, UpstreamLLMError
from lektor_gateway.core.logging import request_id_ctx
from lektor_gateway.domain.models import RewriteRequest, RewriteResponse
from lektor_gateway.domain.prompts import (
    build_system_prompt,
    split_rewritten_and_explanations,
    wrap_user_text,
)
from lektor_gateway.services.diff_engine import compute_word_diff
from lektor_gateway.services.llm_client import LLMProvider, ProviderRegistry

logger = logging.getLogger("lektor.rewriter")


class RewriteService:
    """Orchestrates validation, prompt construction, provider routing, and word-level diffing."""

    def __init__(self, registry: ProviderRegistry, settings: Settings) -> None:
        self._registry = registry
        self._settings = settings

    def _get_fallback_provider(self, req: RewriteRequest, primary_id: str) -> LLMProvider | None:
        """Return optional fallback provider only when caller did not pin an explicit provider."""
        fallback_id = (self._settings.fallback_provider or "").strip().lower()
        if req.provider is not None or not fallback_id or fallback_id == primary_id:
            return None
        try:
            return self._registry.get(fallback_id)
        except Exception:
            return None

    async def rewrite(self, req: RewriteRequest) -> RewriteResponse:
        if len(req.text) > self._settings.max_input_chars:
            raise InputTooLongError(self._settings.max_input_chars)

        provider = self._registry.get(req.provider)
        system_prompt, temperature = build_system_prompt(
            mode=req.mode,
            preserve_formatting=req.preserve_formatting,
            language=req.language,
            formality=req.formality,
            explain=req.explain,
            source_text=req.text,
            instruction=req.instruction,
            protected_terms=req.protected_terms,
        )
        wrapped_text = wrap_user_text(
            req.text,
            mode=req.mode,
            language=req.language,
            instruction=req.instruction,
        )
        start = time.perf_counter()
        fallback_from: str | None = None
        try:
            raw_output = await provider.complete(
                system_prompt=system_prompt,
                user_text=wrapped_text,
                temperature=temperature,
            )
        except UpstreamLLMError:
            fallback = self._get_fallback_provider(req, provider.provider_id)
            if fallback is None:
                raise
            fallback_from = provider.provider_id
            provider = fallback
            raw_output = await provider.complete(
                system_prompt=system_prompt,
                user_text=wrapped_text,
                temperature=temperature,
            )
        latency_ms = int((time.perf_counter() - start) * 1000)

        rewritten, explanations = split_rewritten_and_explanations(raw_output, req.explain)
        diffs = compute_word_diff(req.text, rewritten)
        changed = rewritten != req.text

        # Privacy-safe metrics log: NEVER logs req.text or rewritten.
        logger.info(
            "rewrite_completed",
            extra={
                "extra_fields": {
                    "mode": req.mode.value,
                    "language": req.language.value,
                    "provider": provider.provider_id,
                    "fallback_from": fallback_from,
                    "model": provider.model_name,
                    "input_chars": len(req.text),
                    "output_chars": len(rewritten),
                    "changed": changed,
                    "explain": req.explain,
                    "latency_ms": latency_ms,
                }
            },
        )

        return RewriteResponse(
            request_id=request_id_ctx.get(),
            mode=req.mode,
            language=req.language,
            provider=provider.provider_id,
            fallback_from=fallback_from,
            model=provider.model_name,
            original_text=req.text,
            rewritten_text=rewritten,
            changed=changed,
            diffs=diffs,
            explanations=explanations,
            latency_ms=latency_ms,
        )

    async def rewrite_stream(self, req: RewriteRequest) -> AsyncIterator[str]:
        """Yield SSE frames: 'event: delta' chunks followed by 'event: done' with full JSON."""
        if len(req.text) > self._settings.max_input_chars:
            raise InputTooLongError(self._settings.max_input_chars)

        provider = self._registry.get(req.provider)
        system_prompt, temperature = build_system_prompt(
            mode=req.mode,
            preserve_formatting=req.preserve_formatting,
            language=req.language,
            formality=req.formality,
            explain=req.explain,
            source_text=req.text,
            instruction=req.instruction,
            protected_terms=req.protected_terms,
        )
        wrapped_text = wrap_user_text(
            req.text,
            mode=req.mode,
            language=req.language,
            instruction=req.instruction,
        )
        start = time.perf_counter()
        chunks: list[str] = []
        fallback_from: str | None = None

        try:
            async for delta in provider.stream_complete(
                system_prompt=system_prompt,
                user_text=wrapped_text,
                temperature=temperature,
            ):
                chunks.append(delta)
                yield f"event: delta\ndata: {json.dumps({'delta': delta}, ensure_ascii=False)}\n\n"
        except UpstreamLLMError:
            fallback = self._get_fallback_provider(req, provider.provider_id)
            if chunks or fallback is None:
                raise
            fallback_from = provider.provider_id
            provider = fallback
            async for delta in provider.stream_complete(
                system_prompt=system_prompt,
                user_text=wrapped_text,
                temperature=temperature,
            ):
                chunks.append(delta)
                yield f"event: delta\ndata: {json.dumps({'delta': delta}, ensure_ascii=False)}\n\n"

        rewritten, explanations = split_rewritten_and_explanations("".join(chunks), req.explain)
        latency_ms = int((time.perf_counter() - start) * 1000)
        diffs = compute_word_diff(req.text, rewritten)
        changed = rewritten != req.text

        logger.info(
            "rewrite_stream_completed",
            extra={
                "extra_fields": {
                    "mode": req.mode.value,
                    "language": req.language.value,
                    "provider": provider.provider_id,
                    "fallback_from": fallback_from,
                    "model": provider.model_name,
                    "input_chars": len(req.text),
                    "output_chars": len(rewritten),
                    "changed": changed,
                    "explain": req.explain,
                    "latency_ms": latency_ms,
                }
            },
        )

        final_payload = RewriteResponse(
            request_id=request_id_ctx.get(),
            mode=req.mode,
            language=req.language,
            provider=provider.provider_id,
            fallback_from=fallback_from,
            model=provider.model_name,
            original_text=req.text,
            rewritten_text=rewritten,
            changed=changed,
            diffs=diffs,
            explanations=explanations,
            latency_ms=latency_ms,
        )
        yield f"event: done\ndata: {final_payload.model_dump_json()}\n\n"

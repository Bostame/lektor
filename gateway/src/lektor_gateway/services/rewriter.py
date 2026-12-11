import json
import logging
import time
from collections.abc import AsyncIterator

from lektor_gateway.config import Settings
from lektor_gateway.core.errors import InputTooLongError
from lektor_gateway.core.logging import request_id_ctx
from lektor_gateway.domain.models import RewriteRequest, RewriteResponse
from lektor_gateway.domain.prompts import (
    build_system_prompt,
    split_rewritten_and_explanations,
)
from lektor_gateway.services.diff_engine import compute_word_diff
from lektor_gateway.services.llm_client import ProviderRegistry

logger = logging.getLogger("lektor.rewriter")


class RewriteService:
    """Orchestrates validation, prompt construction, provider routing, and word-level diffing."""

    def __init__(self, registry: ProviderRegistry, settings: Settings) -> None:
        self._registry = registry
        self._settings = settings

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
        )
        start = time.perf_counter()
        raw_output = await provider.complete(
            system_prompt=system_prompt,
            user_text=req.text,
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
        )
        start = time.perf_counter()
        chunks: list[str] = []

        async for delta in provider.stream_complete(
            system_prompt=system_prompt,
            user_text=req.text,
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
            model=provider.model_name,
            original_text=req.text,
            rewritten_text=rewritten,
            changed=changed,
            diffs=diffs,
            explanations=explanations,
            latency_ms=latency_ms,
        )
        yield f"event: done\ndata: {final_payload.model_dump_json()}\n\n"

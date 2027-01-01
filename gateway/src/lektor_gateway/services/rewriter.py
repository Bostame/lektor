import json
import logging
import re
import time
from collections.abc import AsyncIterator

import httpx

from lektor_gateway.config import Settings
from lektor_gateway.core.errors import InputTooLongError, LektorError, UpstreamLLMError
from lektor_gateway.core.logging import request_id_ctx
from lektor_gateway.domain.models import (
    FormalityLevel,
    LanguageCode,
    ProviderInfo,
    RewriteMode,
    RewriteRequest,
    RewriteResponse,
)
from lektor_gateway.domain.prompts import (
    LANGUAGE_META,
    build_system_prompt,
    is_hijacked_output,
    normalize_language_pair,
    resolve_translation_target,
    sanitize_protected_terms,
    split_rewritten_and_explanations,
    wrap_user_text,
)
from lektor_gateway.services.diff_engine import compute_word_diff
from lektor_gateway.services.llm_client import LLMProvider, ProviderRegistry, canonical_provider_id

logger = logging.getLogger("lektor.rewriter")


class RewriteService:
    """Orchestrates validation, prompt construction, provider routing, and word-level diffing."""

    def __init__(self, registry: ProviderRegistry, settings: Settings) -> None:
        self._registry = registry
        self._settings = settings
        self._deepl_client: httpx.AsyncClient | None = None

    def _get_deepl_client(self) -> httpx.AsyncClient:
        if self._deepl_client is None or self._deepl_client.is_closed:
            self._deepl_client = httpx.AsyncClient(
                follow_redirects=False,
                timeout=self._settings.llm_timeout_seconds,
                limits=httpx.Limits(max_keepalive_connections=4, keepalive_expiry=60.0),
            )
        return self._deepl_client

    async def close(self) -> None:
        if self._deepl_client is not None and not self._deepl_client.is_closed:
            await self._deepl_client.aclose()

    def _resolve_provider_id(self, req: RewriteRequest) -> str | None:
        """Resolve explicit request pin -> optional per-pillar override -> default."""
        if req.provider:
            return req.provider.strip().lower()
        if req.mode == RewriteMode.FIX_GRAMMAR and self._settings.fix_provider:
            return self._settings.fix_provider.strip().lower()
        if req.mode == RewriteMode.TRANSLATE and self._settings.translate_provider:
            return self._settings.translate_provider.strip().lower()
        if (
            req.mode not in (RewriteMode.FIX_GRAMMAR, RewriteMode.TRANSLATE)
            and self._settings.rewrite_provider
        ):
            return self._settings.rewrite_provider.strip().lower()
        return None

    async def _translate_deepl(self, req: RewriteRequest) -> RewriteResponse:
        secret = self._settings.deepl_api_key
        key = secret.get_secret_value().strip() if secret else ""
        if not key:
            raise UpstreamLLMError("LEKTOR_DEEPL_API_KEY is not configured on the gateway.")
        is_free = key.endswith(":fx")
        endpoint = (
            "https://api-free.deepl.com/v2/translate"
            if is_free
            else "https://api.deepl.com/v2/translate"
        )
        target = resolve_translation_target(req.text, req.language, req.language_pair)
        if target == LanguageCode.AUTO:
            _, target = normalize_language_pair(req.language_pair)
        meta = LANGUAGE_META[target]
        if not meta.deepl_target:
            raise UpstreamLLMError(
                f"DeepL API does not support {meta.name} ({meta.code.value}) yet. "
                "Use an AI engine for this language."
            )

        clean_terms = sanitize_protected_terms(req.protected_terms)
        payload_text = req.text
        use_xml = False
        if clean_terms:
            payload_text = (
                req.text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
            )
            # Single-pass alternation sorted longest-first prevents nested <keep> corruption
            # even when a protected term literally matches "keep".
            ordered = sorted(clean_terms, key=len, reverse=True)
            pattern = re.compile(
                r"\b(?:" + "|".join(re.escape(term) for term in ordered) + r")\b"
            )
            payload_text = pattern.sub(lambda m: f"<keep>{m.group(0)}</keep>", payload_text)
            use_xml = True

        start = time.perf_counter()

        async def _call_deepl(target_code: LanguageCode) -> tuple[str, str]:
            t_meta = LANGUAGE_META[target_code]
            if not t_meta.deepl_target:
                raise UpstreamLLMError(
                    f"DeepL API does not support {t_meta.name} ({t_meta.code.value}) yet. "
                    "Use an AI engine for this language."
                )
            body: dict[str, object] = {
                "text": [payload_text],
                "target_lang": t_meta.deepl_target,
                "preserve_formatting": True,
            }
            if t_meta.deepl_supports_formality:
                if req.formality == FormalityLevel.FORMAL:
                    body["formality"] = "prefer_more"
                elif req.formality == FormalityLevel.INFORMAL:
                    body["formality"] = "prefer_less"
            if use_xml:
                body["tag_handling"] = "xml"
                body["ignore_tags"] = ["keep"]
            try:
                hc = self._get_deepl_client()
                resp = await hc.post(
                    endpoint,
                    headers={
                        "Authorization": f"DeepL-Auth-Key {key}",
                        "Content-Type": "application/json",
                    },
                    json=body,
                )
            except httpx.HTTPError as exc:
                logger.warning(
                    "deepl_request_error",
                    extra={"extra_fields": {"error_type": type(exc).__name__}},
                )
                raise UpstreamLLMError("Failed to reach DeepL API.") from None
            if resp.status_code >= 400:
                raise UpstreamLLMError(f"DeepL returned HTTP {resp.status_code}")
            try:
                data = resp.json()
            except ValueError as exc:
                raise UpstreamLLMError("Malformed JSON response from DeepL.") from exc
            first = (data.get("translations") or [{}])[0]
            return (
                str(first.get("text") or req.text).strip(),
                str(first.get("detected_source_language") or "").lower(),
            )

        final_target = target
        translated, detected = await _call_deepl(final_target)

        # Self-correction: if Auto guessed the same language DeepL detected, flip once.
        if req.language == LanguageCode.AUTO and detected.startswith(final_target.value.lower()):
            p1, p2 = normalize_language_pair(req.language_pair)
            alt = p2 if final_target == p1 else p1
            if alt != final_target and LANGUAGE_META[alt].deepl_target:
                final_target = alt
                translated, _ = await _call_deepl(alt)

        if use_xml:
            translated = (
                translated.replace("<keep>", "")
                .replace("</keep>", "")
                .replace("&lt;", "<")
                .replace("&gt;", ">")
                .replace("&amp;", "&")
            )
        latency_ms = int((time.perf_counter() - start) * 1000)
        diffs = compute_word_diff(req.text, translated)
        return RewriteResponse(
            request_id=request_id_ctx.get(),
            mode=req.mode,
            language=final_target,
            provider="deepl",
            fallback_from=None,
            model="deepl-free" if is_free else "deepl-pro",
            original_text=req.text,
            rewritten_text=translated,
            changed=translated != req.text,
            diffs=diffs,
            explanations=[],
            latency_ms=latency_ms,
        )

    def _get_fallback_provider(self, req: RewriteRequest, primary_id: str) -> LLMProvider | None:
        """Return optional fallback provider only when caller did not pin an explicit provider."""
        raw_fb = (self._settings.fallback_provider or "").strip().lower()
        fallback_id = canonical_provider_id(raw_fb) if raw_fb else ""
        if req.provider is not None or not fallback_id or fallback_id == primary_id:
            return None
        try:
            return self._registry.get(fallback_id)
        except Exception:
            return None

    def list_providers(self) -> list[ProviderInfo]:
        """Return all configured providers including DeepL when LEKTOR_DEEPL_API_KEY is set."""
        items = self._registry.list_info()
        deepl_secret = self._settings.deepl_api_key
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

    def _resolve_deepl_or_fallback(
        self, req: RewriteRequest, resolved_id: str | None
    ) -> tuple[bool, str | None]:
        """Validate DeepL mode compatibility and handle unsupported-language fallback."""
        if resolved_id != "deepl":
            return False, None
        if req.mode != RewriteMode.TRANSLATE:
            raise LektorError(
                detail="DeepL API only supports translation mode (mode=translate).",
                status_code=400,
                error_type="urn:lektor:error:invalid-provider-mode",
                title="Invalid Provider For Mode",
            )
        p1, p2 = normalize_language_pair(req.language_pair)
        target = resolve_translation_target(req.text, req.language, req.language_pair)
        if target == LanguageCode.AUTO:
            target = p2
        pair_unsupported = not LANGUAGE_META[target].deepl_target or (
            req.language == LanguageCode.AUTO
            and (not LANGUAGE_META[p1].deepl_target or not LANGUAGE_META[p2].deepl_target)
        )
        if pair_unsupported and not req.provider:
            return False, "deepl"
        return True, None

    def validate_stream_request(self, req: RewriteRequest) -> None:
        """Validate input bounds & provider before opening an SSE StreamingResponse."""
        if len(req.text) > self._settings.max_input_chars:
            raise InputTooLongError(self._settings.max_input_chars)
        resolved_id = self._resolve_provider_id(req)
        use_deepl, _ = self._resolve_deepl_or_fallback(req, resolved_id)
        if use_deepl:
            secret = self._settings.deepl_api_key
            if not secret or not secret.get_secret_value().strip():
                raise UpstreamLLMError("DeepL API key is not configured on this gateway.")
            target = resolve_translation_target(req.text, req.language, req.language_pair)
            if target == LanguageCode.AUTO:
                _, target = normalize_language_pair(req.language_pair)
            if not LANGUAGE_META[target].deepl_target:
                raise UpstreamLLMError(
                    f"DeepL API does not support {LANGUAGE_META[target].name} yet."
                )
        else:
            self._registry.get(None if resolved_id == "deepl" else resolved_id)

    async def rewrite(self, req: RewriteRequest) -> RewriteResponse:
        if len(req.text) > self._settings.max_input_chars:
            raise InputTooLongError(self._settings.max_input_chars)

        resolved_id = self._resolve_provider_id(req)
        use_deepl, fallback_from = self._resolve_deepl_or_fallback(req, resolved_id)
        if use_deepl:
            return await self._translate_deepl(req)
        if fallback_from == "deepl":
            resolved_id = None

        provider = self._registry.get(resolved_id)
        system_prompt, temperature = build_system_prompt(
            mode=req.mode,
            preserve_formatting=req.preserve_formatting,
            language=req.language,
            formality=req.formality,
            explain=req.explain,
            source_text=req.text,
            instruction=req.instruction,
            protected_terms=req.protected_terms,
            language_pair=req.language_pair,
        )
        wrapped_text = wrap_user_text(
            req.text,
            mode=req.mode,
            language=req.language,
            instruction=req.instruction,
            language_pair=req.language_pair,
        )
        start = time.perf_counter()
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
        # Layer-3 output drift guard: if a custom instruction still caused unsolicited code
        # generation on a plain-text draft, safely re-run without the custom instruction.
        if req.instruction and is_hijacked_output(req.text, rewritten):
            safe_sys, safe_temp = build_system_prompt(
                mode=req.mode,
                preserve_formatting=req.preserve_formatting,
                language=req.language,
                formality=req.formality,
                explain=req.explain,
                source_text=req.text,
                instruction=None,
                protected_terms=req.protected_terms,
                language_pair=req.language_pair,
            )
            safe_user = wrap_user_text(
                req.text,
                mode=req.mode,
                language=req.language,
                instruction=None,
                language_pair=req.language_pair,
            )
            raw_output = await provider.complete(
                system_prompt=safe_sys,
                user_text=safe_user,
                temperature=safe_temp,
            )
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

        resolved_id = self._resolve_provider_id(req)
        use_deepl, fallback_from = self._resolve_deepl_or_fallback(req, resolved_id)
        if use_deepl:
            try:
                final_payload = await self._translate_deepl(req)
            except LektorError as exc:
                yield (
                    f"event: error\ndata: "
                    f"{json.dumps({'detail': exc.detail, 'status': exc.status_code})}\n\n"
                )
                return
            yield (
                f"event: delta\ndata: "
                f"{json.dumps({'delta': final_payload.rewritten_text}, ensure_ascii=False)}\n\n"
            )
            yield f"event: done\ndata: {final_payload.model_dump_json()}\n\n"
            return
        if fallback_from == "deepl":
            resolved_id = None

        provider = self._registry.get(resolved_id)
        system_prompt, temperature = build_system_prompt(
            mode=req.mode,
            preserve_formatting=req.preserve_formatting,
            language=req.language,
            formality=req.formality,
            explain=req.explain,
            source_text=req.text,
            instruction=req.instruction,
            protected_terms=req.protected_terms,
            language_pair=req.language_pair,
        )
        wrapped_text = wrap_user_text(
            req.text,
            mode=req.mode,
            language=req.language,
            instruction=req.instruction,
            language_pair=req.language_pair,
        )
        start = time.perf_counter()
        chunks: list[str] = []

        try:
            async for delta in provider.stream_complete(
                system_prompt=system_prompt,
                user_text=wrapped_text,
                temperature=temperature,
            ):
                chunks.append(delta)
                yield f"event: delta\ndata: {json.dumps({'delta': delta}, ensure_ascii=False)}\n\n"
        except UpstreamLLMError as exc:
            fallback = self._get_fallback_provider(req, provider.provider_id)
            if chunks or fallback is None:
                err_payload = json.dumps({"detail": exc.detail}, ensure_ascii=False)
                yield f"event: error\ndata: {err_payload}\n\n"
                return
            fallback_from = provider.provider_id
            provider = fallback
            try:
                async for delta in provider.stream_complete(
                    system_prompt=system_prompt,
                    user_text=wrapped_text,
                    temperature=temperature,
                ):
                    chunks.append(delta)
                    yield (
                        f"event: delta\ndata: "
                        f"{json.dumps({'delta': delta}, ensure_ascii=False)}\n\n"
                    )
            except UpstreamLLMError as fb_exc:
                err_payload = json.dumps({"detail": fb_exc.detail}, ensure_ascii=False)
                yield f"event: error\ndata: {err_payload}\n\n"
                return

        rewritten, explanations = split_rewritten_and_explanations("".join(chunks), req.explain)
        if req.instruction and is_hijacked_output(req.text, rewritten):
            safe_sys, safe_temp = build_system_prompt(
                mode=req.mode,
                preserve_formatting=req.preserve_formatting,
                language=req.language,
                formality=req.formality,
                explain=req.explain,
                source_text=req.text,
                instruction=None,
                protected_terms=req.protected_terms,
                language_pair=req.language_pair,
            )
            safe_wrapped = wrap_user_text(
                req.text,
                mode=req.mode,
                language=req.language,
                instruction=None,
                language_pair=req.language_pair,
            )
            try:
                safe_raw = await provider.complete(
                    system_prompt=safe_sys,
                    user_text=safe_wrapped,
                    temperature=safe_temp,
                )
                rewritten, explanations = split_rewritten_and_explanations(safe_raw, req.explain)
            except UpstreamLLMError:
                rewritten, explanations = req.text, []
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

    async def rewrite_raw_stream(self, req: RewriteRequest) -> AsyncIterator[str]:
        """Yield raw text deltas without SSE JSON framing or post-stream word-diff computation.

        Used by OpenAI-compatible `/v1/chat/completions` streaming to avoid double JSON
        serialization and unused diff computation.
        """
        self.validate_stream_request(req)
        resolved_id = self._resolve_provider_id(req)
        use_deepl, fallback_from = self._resolve_deepl_or_fallback(req, resolved_id)
        if use_deepl:
            final_payload = await self._translate_deepl(req)
            if final_payload.rewritten_text:
                yield final_payload.rewritten_text
            return
        if fallback_from == "deepl":
            resolved_id = None

        provider = self._registry.get(resolved_id)
        system_prompt, temperature = build_system_prompt(
            mode=req.mode,
            preserve_formatting=req.preserve_formatting,
            language=req.language,
            formality=req.formality,
            explain=req.explain,
            source_text=req.text,
            instruction=req.instruction,
            protected_terms=req.protected_terms,
            language_pair=req.language_pair,
        )
        wrapped_text = wrap_user_text(
            req.text,
            mode=req.mode,
            language=req.language,
            instruction=req.instruction,
            language_pair=req.language_pair,
        )
        yielded_any = False
        try:
            async for delta in provider.stream_complete(
                system_prompt=system_prompt,
                user_text=wrapped_text,
                temperature=temperature,
            ):
                yielded_any = True
                yield delta
        except UpstreamLLMError:
            fallback = self._get_fallback_provider(req, provider.provider_id)
            if yielded_any or fallback is None:
                raise
            async for delta in fallback.stream_complete(
                system_prompt=system_prompt,
                user_text=wrapped_text,
                temperature=temperature,
            ):
                yield delta

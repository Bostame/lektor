import asyncio
import json
import logging
import re
from abc import ABC, abstractmethod
from collections.abc import AsyncIterator
from typing import Any

import httpx

from lektor_gateway.config import Settings
from lektor_gateway.core.errors import LektorError, UpstreamLLMError
from lektor_gateway.domain.models import ProviderInfo

logger = logging.getLogger("lektor.llm")

_MAX_STREAM_BYTES = 262_144  # 256 KiB cap matching macOS & Desktop SSE safety bounds


class UnknownProviderError(LektorError):
    def __init__(self, provider_id: str, available: list[str]) -> None:
        super().__init__(
            status_code=400,
            error_type="urn:lektor:error:unknown-provider",
            title="Unknown AI Provider",
            detail=(
                f"Provider '{provider_id}' is not configured. "
                f"Available: {', '.join(available)}."
            ),
        )


class LLMProvider(ABC):
    """Abstract interface for any AI inference backend."""

    @property
    @abstractmethod
    def provider_id(self) -> str: ...

    @property
    @abstractmethod
    def label(self) -> str: ...

    @property
    @abstractmethod
    def model_name(self) -> str: ...

    @abstractmethod
    async def complete(self, system_prompt: str, user_text: str, temperature: float) -> str: ...

    async def stream_complete(
        self, system_prompt: str, user_text: str, temperature: float
    ) -> AsyncIterator[str]:
        """Stream text chunks as they arrive; defaults to yielding the full completion."""
        yield await self.complete(system_prompt, user_text, temperature)

    @abstractmethod
    async def health_check(self) -> bool: ...

    @abstractmethod
    async def close(self) -> None: ...


class OpenAICompatibleProvider(LLMProvider):
    """Resilient async client for Ollama, vLLM, llama.cpp, OpenAI/Codex, Gemini, and Mistral."""

    def __init__(
        self,
        *,
        provider_id: str,
        label: str,
        base_url: str,
        api_key: str,
        model: str,
        timeout_seconds: float = 25.0,
        connect_timeout_seconds: float = 2.0,
        max_retries: int = 2,
        fail_fast_on_connect: bool = False,
        client: httpx.AsyncClient | None = None,
    ) -> None:
        self._provider_id = provider_id
        self._label = label
        self._base_url = base_url.rstrip("/")
        self._model = model
        self._max_retries = max_retries
        self._fail_fast_on_connect = fail_fast_on_connect
        self._owns_client = client is None
        self._client = client or httpx.AsyncClient(
            base_url=self._base_url,
            follow_redirects=False,
            timeout=httpx.Timeout(timeout_seconds, connect=connect_timeout_seconds),
            limits=httpx.Limits(max_keepalive_connections=10, keepalive_expiry=60.0),
            headers={
                "Authorization": f"Bearer {api_key}",
                "Content-Type": "application/json",
            },
        )
        self._resolved_effort: str | None = None
        self._effort_probed: bool = False

    def _is_openai_reasoning_model(self) -> bool:
        m = self._model.lower()
        return self._provider_id == "openai" and m.startswith(
            ("o1", "o3", "o4", "gpt-5", "gpt-6")
        )

    def _effort_candidates(self) -> list[str | None]:
        if self._effort_probed:
            return [self._resolved_effort, None] if self._resolved_effort is not None else [None]
        m = self._model.lower()
        if self._provider_id == "gemini":
            if "flash-lite" in m:
                return ["none", "minimal", None]
            return ["none", "minimal", "low", None]
        if self._is_openai_reasoning_model():
            return ["minimal", "low", None]
        return [None]

    @property
    def provider_id(self) -> str:
        return self._provider_id

    @property
    def label(self) -> str:
        return self._label

    @property
    def model_name(self) -> str:
        return self._model

    async def complete(self, system_prompt: str, user_text: str, temperature: float) -> str:
        payload: dict[str, Any] = {
            "model": self._model,
            "messages": [
                {"role": "system", "content": system_prompt},
                {"role": "user", "content": user_text},
            ],
        }
        if not self._is_openai_reasoning_model():
            payload["temperature"] = temperature

        last_exc: Exception | None = None
        candidates = self._effort_candidates()
        for idx, effort in enumerate(candidates):
            is_last = idx == len(candidates) - 1
            if effort is not None:
                payload["reasoning_effort"] = effort
            else:
                payload.pop("reasoning_effort", None)
            rejected_effort = False
            for attempt in range(self._max_retries + 1):
                try:
                    resp = await self._client.post("/chat/completions", json=payload)
                    if resp.status_code == 400 and effort is not None and not is_last:
                        self._effort_probed = False
                        self._resolved_effort = None
                        rejected_effort = True
                        break
                    resp.raise_for_status()
                    self._resolved_effort = effort
                    self._effort_probed = True
                    data = resp.json()
                    content = data["choices"][0]["message"]["content"]
                    if not isinstance(content, str):
                        raise UpstreamLLMError("Upstream LLM returned non-text content.")
                    return content.strip()
                except (httpx.TimeoutException, httpx.TransportError, httpx.HTTPStatusError) as exc:
                    last_exc = exc
                    if self._fail_fast_on_connect and isinstance(
                        exc, (httpx.ConnectTimeout, httpx.ConnectError)
                    ):
                        break
                    is_retryable = isinstance(
                        exc, (httpx.TimeoutException, httpx.TransportError)
                    ) or (
                        isinstance(exc, httpx.HTTPStatusError)
                        and exc.response.status_code >= 500
                    )
                    if not is_retryable or attempt >= self._max_retries:
                        break
                    backoff = 0.25 * (2**attempt)
                    logger.warning(
                        "llm_retry",
                        extra={
                            "extra_fields": {
                                "provider": self._provider_id,
                                "attempt": attempt + 1,
                                "backoff_sec": backoff,
                            }
                        },
                    )
                    await asyncio.sleep(backoff)
                except (KeyError, IndexError, ValueError, TypeError, AttributeError) as exc:
                    raise UpstreamLLMError("Malformed response from upstream LLM.") from exc
            if rejected_effort:
                continue
            break

        logger.error(
            "llm_request_failed",
            extra={
                "extra_fields": {
                    "provider": self._provider_id,
                    "error_type": type(last_exc).__name__,
                }
            },
        )
        raise UpstreamLLMError(f"Failed to get a completion from provider '{self._provider_id}'.")

    async def stream_complete(
        self, system_prompt: str, user_text: str, temperature: float
    ) -> AsyncIterator[str]:
        """Stream token deltas via OpenAI-compatible Server-Sent Events."""
        payload: dict[str, Any] = {
            "model": self._model,
            "stream": True,
            "messages": [
                {"role": "system", "content": system_prompt},
                {"role": "user", "content": user_text},
            ],
        }
        if not self._is_openai_reasoning_model():
            payload["temperature"] = temperature
        try:
            candidates = self._effort_candidates()
            for idx, effort in enumerate(candidates):
                is_last = idx == len(candidates) - 1
                if effort is not None:
                    payload["reasoning_effort"] = effort
                else:
                    payload.pop("reasoning_effort", None)
                async with self._client.stream("POST", "/chat/completions", json=payload) as resp:
                    if resp.status_code == 400 and effort is not None and not is_last:
                        self._effort_probed = False
                        self._resolved_effort = None
                        continue
                    resp.raise_for_status()
                    self._resolved_effort = effort
                    self._effort_probed = True
                    stream_bytes = 0
                    async for line in resp.aiter_lines():
                        stream_bytes += len(line.encode("utf-8"))
                        if stream_bytes > _MAX_STREAM_BYTES:
                            raise UpstreamLLMError(
                                "Upstream stream response exceeded safety size limit."
                            )
                        if not line.startswith("data:"):
                            continue
                        raw = line[5:].strip()
                        if not raw or raw == "[DONE]":
                            break
                        try:
                            chunk = json.loads(raw)
                            choices = chunk.get("choices")
                            if not isinstance(choices, list) or not choices:
                                continue
                            first = choices[0]
                            delta_obj = first.get("delta") if isinstance(first, dict) else None
                            delta = (
                                delta_obj.get("content") if isinstance(delta_obj, dict) else None
                            )
                            if isinstance(delta, str) and delta:
                                yield delta
                        except (KeyError, IndexError, ValueError, TypeError, AttributeError):
                            continue
                    return
        except (httpx.TimeoutException, httpx.TransportError, httpx.HTTPStatusError) as exc:
            logger.error(
                "llm_stream_failed",
                extra={
                    "extra_fields": {
                        "provider": self._provider_id,
                        "error_type": type(exc).__name__,
                    }
                },
            )
            raise UpstreamLLMError(
                f"Failed to stream completion from provider '{self._provider_id}'."
            ) from exc

    async def health_check(self) -> bool:
        try:
            resp = await self._client.get("/models", timeout=3.0)
            return resp.status_code == 200
        except httpx.HTTPError:
            return False

    async def close(self) -> None:
        if self._owns_client:
            await self._client.aclose()


class AnthropicProvider(LLMProvider):
    """Native async client for Anthropic Claude (/v1/messages)."""

    def __init__(
        self,
        *,
        api_key: str,
        model: str,
        base_url: str = "https://api.anthropic.com",
        timeout_seconds: float = 25.0,
        connect_timeout_seconds: float = 2.0,
        max_retries: int = 2,
        fail_fast_on_connect: bool = False,
        client: httpx.AsyncClient | None = None,
    ) -> None:
        self._model = model
        self._max_retries = max_retries
        self._fail_fast_on_connect = fail_fast_on_connect
        self._owns_client = client is None
        self._client = client or httpx.AsyncClient(
            base_url=base_url.rstrip("/"),
            follow_redirects=False,
            timeout=httpx.Timeout(timeout_seconds, connect=connect_timeout_seconds),
            limits=httpx.Limits(max_keepalive_connections=10, keepalive_expiry=60.0),
            headers={
                "x-api-key": api_key,
                "anthropic-version": "2023-06-01",
                "Content-Type": "application/json",
            },
        )

    @property
    def provider_id(self) -> str:
        return "claude"

    @property
    def label(self) -> str:
        return "Anthropic Claude"

    @property
    def model_name(self) -> str:
        return self._model

    async def complete(self, system_prompt: str, user_text: str, temperature: float) -> str:
        payload = {
            "model": self._model,
            "max_tokens": 4096,
            "temperature": temperature,
            "system": system_prompt,
            "messages": [{"role": "user", "content": user_text}],
        }

        last_exc: Exception | None = None
        for attempt in range(self._max_retries + 1):
            try:
                resp = await self._client.post("/v1/messages", json=payload)
                resp.raise_for_status()
                data = resp.json()
                blocks = data.get("content", [])
                text = "".join(b.get("text", "") for b in blocks if b.get("type") == "text")
                if not text:
                    raise UpstreamLLMError("Claude returned empty content.")
                return text.strip()
            except (httpx.TimeoutException, httpx.TransportError, httpx.HTTPStatusError) as exc:
                last_exc = exc
                if self._fail_fast_on_connect and isinstance(
                    exc, (httpx.ConnectTimeout, httpx.ConnectError)
                ):
                    break
                is_retryable = isinstance(
                    exc, (httpx.TimeoutException, httpx.TransportError)
                ) or (isinstance(exc, httpx.HTTPStatusError) and exc.response.status_code >= 500)
                if not is_retryable or attempt >= self._max_retries:
                    break
                await asyncio.sleep(0.25 * (2**attempt))
            except (KeyError, ValueError, TypeError, AttributeError) as exc:
                raise UpstreamLLMError("Malformed response from Claude.") from exc

        logger.error(
            "llm_request_failed",
            extra={"extra_fields": {"provider": "claude", "error_type": type(last_exc).__name__}},
        )
        raise UpstreamLLMError("Failed to get a completion from provider 'claude'.")

    async def stream_complete(
        self, system_prompt: str, user_text: str, temperature: float
    ) -> AsyncIterator[str]:
        """Stream token deltas via native Anthropic /v1/messages SSE."""
        payload = {
            "model": self._model,
            "max_tokens": 4096,
            "temperature": temperature,
            "stream": True,
            "system": system_prompt,
            "messages": [{"role": "user", "content": user_text}],
        }
        try:
            async with self._client.stream("POST", "/v1/messages", json=payload) as resp:
                resp.raise_for_status()
                stream_bytes = 0
                async for line in resp.aiter_lines():
                    stream_bytes += len(line.encode("utf-8"))
                    if stream_bytes > _MAX_STREAM_BYTES:
                        raise UpstreamLLMError(
                            "Upstream stream response exceeded safety size limit."
                        )
                    if not line.startswith("data:"):
                        continue
                    raw = line[5:].strip()
                    if not raw:
                        continue
                    try:
                        event = json.loads(raw)
                        if not isinstance(event, dict):
                            continue
                        ev_type = event.get("type")
                        if ev_type == "content_block_delta":
                            delta_obj = event.get("delta")
                            text = (
                                delta_obj.get("text")
                                if isinstance(delta_obj, dict)
                                else None
                            )
                            if isinstance(text, str) and text:
                                yield text
                        elif ev_type == "error":
                            raise UpstreamLLMError("Anthropic Claude returned a streaming error.")
                    except (KeyError, IndexError, ValueError, TypeError, AttributeError):
                        continue
        except (httpx.TimeoutException, httpx.TransportError, httpx.HTTPStatusError) as exc:
            logger.error(
                "llm_stream_failed",
                extra={"extra_fields": {"provider": "claude", "error_type": type(exc).__name__}},
            )
            raise UpstreamLLMError("Failed to stream completion from provider 'claude'.") from exc

    async def health_check(self) -> bool:
        try:
            resp = await self._client.get("/v1/models", timeout=3.0)
            return resp.status_code == 200
        except httpx.HTTPError:
            return False

    async def close(self) -> None:
        if self._owns_client:
            await self._client.aclose()


_PROVIDER_ALIASES: dict[str, str] = {
    "homelab": "self-hosted",
    "self_hosted": "self-hosted",
}


def canonical_provider_id(provider_id: str) -> str:
    """Normalize provider IDs and map legacy aliases (e.g. 'homelab' -> 'self-hosted')."""
    normalized = provider_id.strip().lower()
    return _PROVIDER_ALIASES.get(normalized, normalized)


class ProviderRegistry:
    """Manages multiple named AI providers and routes requests dynamically."""

    def __init__(self, providers: dict[str, LLMProvider], default_id: str) -> None:
        if not providers:
            raise ValueError("At least one AI provider must be configured.")
        resolved_default = canonical_provider_id(default_id)
        if resolved_default not in providers:
            resolved_default = default_id if default_id in providers else next(iter(providers))
        self._providers = providers
        self._default_id = resolved_default

    @property
    def default_id(self) -> str:
        return self._default_id

    def get(self, provider_id: str | None = None) -> LLMProvider:
        target = provider_id or self._default_id
        provider = self._providers.get(target)
        if provider is None:
            canonical = canonical_provider_id(target)
            provider = self._providers.get(canonical)
        if provider is None:
            raise UnknownProviderError(target, list(self._providers.keys()))
        return provider

    def register(self, provider: LLMProvider) -> None:
        """Dynamically register an additional provider (e.g. auto-discovered local models)."""
        if provider.provider_id not in self._providers:
            self._providers[provider.provider_id] = provider

    def list_info(self) -> list[ProviderInfo]:
        return [
            ProviderInfo(
                id=pid,
                label=p.label,
                model=p.model_name,
                is_default=(pid == self._default_id),
            )
            for pid, p in self._providers.items()
        ]

    async def close_all(self) -> None:
        for provider in self._providers.values():
            await provider.close()


def _extra_self_hosted_provider_id(model_name: str) -> str:
    """Create a stable URL-safe provider ID like 'self-hosted:qwen3-4b-instruct'."""
    slug = re.sub(r"[^a-z0-9._-]+", "-", model_name.strip().lower()).strip("-")
    return f"self-hosted:{slug[:64]}" if slug else ""


def build_provider_registry(settings: Settings) -> ProviderRegistry:
    """Build the provider registry from environment settings."""
    has_fallback = bool((settings.fallback_provider or "").strip())
    default_id = canonical_provider_id(settings.default_provider)
    primary_self_hosted = OpenAICompatibleProvider(
        provider_id="self-hosted",
        label="Self-Hosted AI",
        base_url=settings.llm_base_url,
        api_key=settings.llm_api_key.get_secret_value(),
        model=settings.llm_model,
        timeout_seconds=settings.llm_timeout_seconds,
        connect_timeout_seconds=settings.llm_connect_timeout_seconds,
        max_retries=settings.llm_max_retries,
        fail_fast_on_connect=(has_fallback and default_id == "self-hosted"),
    )
    providers: dict[str, LLMProvider] = {"self-hosted": primary_self_hosted}

    primary_model_key = settings.llm_model.strip().lower()
    seen_self_hosted_models = {primary_model_key}
    for raw_extra in settings.llm_extra_models.split(","):
        extra_model = raw_extra.strip()
        if (
            not extra_model
            or extra_model.lower() in seen_self_hosted_models
            or extra_model.lower() == "auto"
        ):
            continue
        pid = _extra_self_hosted_provider_id(extra_model)
        if not pid or pid in providers:
            continue
        seen_self_hosted_models.add(extra_model.lower())
        providers[pid] = OpenAICompatibleProvider(
            provider_id=pid,
            label="Self-Hosted AI",
            base_url=settings.llm_base_url,
            api_key=settings.llm_api_key.get_secret_value(),
            model=extra_model,
            timeout_seconds=settings.llm_timeout_seconds,
            connect_timeout_seconds=settings.llm_connect_timeout_seconds,
            max_retries=settings.llm_max_retries,
            fail_fast_on_connect=(has_fallback and default_id == pid),
            client=primary_self_hosted._client,
        )

    if settings.gemini_api_key and settings.gemini_api_key.get_secret_value():
        providers["gemini"] = OpenAICompatibleProvider(
            provider_id="gemini",
            label="Google Gemini",
            base_url=settings.gemini_base_url,
            api_key=settings.gemini_api_key.get_secret_value(),
            model=settings.gemini_model,
            timeout_seconds=settings.llm_timeout_seconds,
            connect_timeout_seconds=settings.llm_connect_timeout_seconds,
            max_retries=settings.llm_max_retries,
            fail_fast_on_connect=(has_fallback and default_id == "gemini"),
        )

    if settings.openai_api_key and settings.openai_api_key.get_secret_value():
        providers["openai"] = OpenAICompatibleProvider(
            provider_id="openai",
            label="OpenAI / Codex",
            base_url=settings.openai_base_url,
            api_key=settings.openai_api_key.get_secret_value(),
            model=settings.openai_model,
            timeout_seconds=settings.llm_timeout_seconds,
            connect_timeout_seconds=settings.llm_connect_timeout_seconds,
            max_retries=settings.llm_max_retries,
            fail_fast_on_connect=(has_fallback and default_id == "openai"),
        )

    if settings.anthropic_api_key and settings.anthropic_api_key.get_secret_value():
        providers["claude"] = AnthropicProvider(
            api_key=settings.anthropic_api_key.get_secret_value(),
            model=settings.anthropic_model,
            base_url=settings.anthropic_base_url,
            timeout_seconds=settings.llm_timeout_seconds,
            connect_timeout_seconds=settings.llm_connect_timeout_seconds,
            max_retries=settings.llm_max_retries,
            fail_fast_on_connect=(has_fallback and default_id == "claude"),
        )

    if settings.mistral_api_key and settings.mistral_api_key.get_secret_value():
        providers["mistral"] = OpenAICompatibleProvider(
            provider_id="mistral",
            label="Mistral AI",
            base_url=settings.mistral_base_url,
            api_key=settings.mistral_api_key.get_secret_value(),
            model=settings.mistral_model,
            timeout_seconds=settings.llm_timeout_seconds,
            connect_timeout_seconds=settings.llm_connect_timeout_seconds,
            max_retries=settings.llm_max_retries,
            fail_fast_on_connect=(has_fallback and default_id == "mistral"),
        )

    return ProviderRegistry(providers=providers, default_id=settings.default_provider)


_NON_CHAT_MODEL_RE = re.compile(
    r"(?:embed|bge-|minilm|rerank|whisper|tts-|dall-e|imagen|moderation|audio|realtime|transcribe)",
    re.IGNORECASE,
)


async def auto_discover_self_hosted_models(settings: Settings, registry: ProviderRegistry) -> int:
    """When LEKTOR_LLM_EXTRA_MODELS includes 'auto', discover pulled models via GET /models."""
    tokens = {t.strip().lower() for t in settings.llm_extra_models.split(",") if t.strip()}
    if "auto" not in tokens:
        return 0
    base = settings.llm_base_url.rstrip("/")
    headers = {"Authorization": f"Bearer {settings.llm_api_key.get_secret_value()}"}
    try:
        async with httpx.AsyncClient(timeout=2.5, follow_redirects=False) as hc:
            resp = await hc.get(f"{base}/models", headers=headers)
            if resp.status_code != 200:
                return 0
            payload = resp.json()
    except Exception:
        return 0

    shared_client: httpx.AsyncClient | None = None
    try:
        primary = registry.get("self-hosted")
        if isinstance(primary, OpenAICompatibleProvider):
            shared_client = primary._client
    except UnknownProviderError:
        shared_client = None

    existing_models = {info.model.strip().lower() for info in registry.list_info()}
    added = 0
    for item in payload.get("data") or []:
        if not isinstance(item, dict):
            continue
        name = str(item.get("id") or "").strip()
        if not name or _NON_CHAT_MODEL_RE.search(name) or name.lower() in existing_models:
            continue
        pid = _extra_self_hosted_provider_id(name)
        if not pid:
            continue
        existing_models.add(name.lower())
        registry.register(
            OpenAICompatibleProvider(
                provider_id=pid,
                label="Self-Hosted AI",
                base_url=settings.llm_base_url,
                api_key=settings.llm_api_key.get_secret_value(),
                model=name,
                timeout_seconds=settings.llm_timeout_seconds,
                connect_timeout_seconds=settings.llm_connect_timeout_seconds,
                max_retries=settings.llm_max_retries,
                client=shared_client,
            )
        )
        added += 1
        if added >= 8:
            break
    return added

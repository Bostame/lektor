import logging

import pytest
from fastapi.testclient import TestClient
from pydantic import SecretStr

from lektor_gateway.api.routes_openai import _VIRTUAL_WRITING_MODELS
from lektor_gateway.config import Settings
from lektor_gateway.core.errors import UpstreamLLMError
from lektor_gateway.domain.models import RewriteMode
from lektor_gateway.main import create_app
from lektor_gateway.services.llm_client import ProviderRegistry
from tests.conftest import FakeLLMProvider

AUTH_HEADERS = {"Authorization": "Bearer test-secret-key"}


def _build_client(
    *,
    openai_compat_enabled: bool = False,
    primary_fail: bool = False,
    fallback_provider: str | None = None,
) -> tuple[TestClient, FakeLLMProvider, FakeLLMProvider]:
    primary = FakeLLMProvider(
        provider_id="self-hosted",
        label="Self-Hosted AI",
        model="qwen2.5:7b-instruct",
        reply="Fixed cleanly.",
    )
    if primary_fail:

        async def _fail(*_args: object, **_kwargs: object) -> str:
            raise UpstreamLLMError("Primary offline")

        primary.complete = _fail  # type: ignore[method-assign]

    backup = FakeLLMProvider(
        provider_id="gemini",
        label="Google Gemini",
        model="gemini-2.5-flash-lite",
        reply="Fallback reply ready.",
    )
    registry = ProviderRegistry(
        providers={"self-hosted": primary, "gemini": backup},
        default_id="self-hosted",
    )

    settings = Settings(
        api_key=SecretStr("test-secret-key"),
        default_provider="self-hosted",
        fallback_provider=fallback_provider,
        openai_compat_enabled=openai_compat_enabled,
        enable_harper=False,
        languagetool_url=None,
    )
    app = create_app(settings=settings, registry=registry)
    return TestClient(app), primary, backup


def test_pwa_app_starts_auth_locked(client: TestClient) -> None:
    r = client.get("/app")
    assert r.status_code == 200
    html = r.text
    assert 'id="mainView" class="view-stack hidden"' in html
    assert 'id="settingsBtn" class="icon-btn hidden"' in html
    assert 'id="settingsPanel" class="settings-panel"' in html


def test_openai_models_requires_auth(client: TestClient) -> None:
    assert client.get("/v1/models").status_code == 401
    resp = client.post(
        "/v1/chat/completions",
        json={"model": "lektor-fix", "messages": [{"role": "user", "content": "hi"}]},
    )
    assert resp.status_code == 401


def test_openai_models_default_vs_compat_enabled() -> None:
    c_off, _, _ = _build_client(openai_compat_enabled=False)
    with c_off:
        r = c_off.get("/v1/models", headers=AUTH_HEADERS)
        assert r.status_code == 200
        ids = [m["id"] for m in r.json()["data"]]
        assert "lektor-fix" in ids
        assert "lektor-formal" in ids
        assert "lektor-translate" in ids
        assert "lektor-chat" not in ids

    c_on, _, _ = _build_client(openai_compat_enabled=True)
    with c_on:
        r = c_on.get("/v1/models", headers=AUTH_HEADERS)
        assert r.status_code == 200
        ids = [m["id"] for m in r.json()["data"]]
        assert "lektor-fix" in ids
        assert "lektor-chat" in ids
        assert "self-hosted" in ids
        assert "gemini" in ids


def test_openai_virtual_writing_model_json_and_stream() -> None:
    c, _, _ = _build_client(openai_compat_enabled=False)
    with c:
        r = c.post(
            "/v1/chat/completions",
            headers=AUTH_HEADERS,
            json={
                "model": "lektor-fix",
                "messages": [{"role": "user", "content": "Thsi is a bad sentnce."}],
            },
        )
        assert r.status_code == 200
        body = r.json()
        assert body["object"] == "chat.completion"
        assert body["model"] == "lektor-fix"
        assert body["choices"][0]["message"]["role"] == "assistant"
        assert body["choices"][0]["message"]["content"] == "Fixed cleanly."

        rs = c.post(
            "/v1/chat/completions",
            headers=AUTH_HEADERS,
            json={
                "model": "lektor-formal",
                "stream": True,
                "messages": [{"role": "user", "content": "hey can u send the file"}],
            },
        )
        assert rs.status_code == 200
        assert "text/event-stream" in rs.headers["content-type"]
        assert "chat.completion.chunk" in rs.text
        assert "Fixed cleanly." in rs.text
        assert "data: [DONE]" in rs.text


def test_openai_passthrough_blocked_when_disabled() -> None:
    c, _, _ = _build_client(openai_compat_enabled=False)
    with c:
        r = c.post(
            "/v1/chat/completions",
            headers=AUTH_HEADERS,
            json={
                "model": "lektor-chat",
                "messages": [
                    {"role": "system", "content": "Draft a polite email reply."},
                    {"role": "user", "content": "Say thanks and confirm Friday at 10am."},
                ],
            },
        )
        assert r.status_code == 403
        assert "LEKTOR_OPENAI_COMPAT_ENABLED" in r.json()["detail"]


def test_openai_passthrough_enabled_preserves_system_prompt_and_fails_over() -> None:
    c, primary, _ = _build_client(openai_compat_enabled=True)
    with c:
        r = c.post(
            "/v1/chat/completions",
            headers=AUTH_HEADERS,
            json={
                "model": "lektor-chat",
                "messages": [
                    {"role": "system", "content": "You are an eM Client email assistant."},
                    {"role": "user", "content": "Confirm Friday 10:00."},
                ],
            },
        )
        assert r.status_code == 200
        assert r.json()["choices"][0]["message"]["content"] == "Fixed cleanly."
        assert "eM Client" in (primary.last_system_prompt or "")

    c_fb, _, _ = _build_client(
        openai_compat_enabled=True,
        primary_fail=True,
        fallback_provider="gemini",
    )
    with c_fb:
        r_fb = c_fb.post(
            "/v1/chat/completions",
            headers=AUTH_HEADERS,
            json={
                "model": "lektor-chat",
                "messages": [{"role": "user", "content": "Summarize this email."}],
            },
        )
        assert r_fb.status_code == 200
        assert r_fb.json()["choices"][0]["message"]["content"] == "Fallback reply ready."


def test_virtual_models_cover_every_rewrite_mode() -> None:
    """Dynamic parity guard: every RewriteMode enum value must be exposed in /v1/models."""
    assert set(_VIRTUAL_WRITING_MODELS.values()) == set(RewriteMode)


def test_openai_security_auth_headers_and_opt_in_isolation() -> None:
    c, _, _ = _build_client(openai_compat_enabled=False)
    with c:
        # Wrong scheme & wrong token must both be rejected with 401
        assert c.get("/v1/models", headers={"Authorization": "Basic abc"}).status_code == 401
        assert c.get("/v1/models", headers={"Authorization": "Bearer wrong"}).status_code == 401
        # Even targeting a real provider ID is blocked when passthrough is disabled
        for target in ("self-hosted", "gemini", "gpt-4o-mini"):
            r = c.post(
                "/v1/chat/completions",
                headers=AUTH_HEADERS,
                json={"model": target, "messages": [{"role": "user", "content": "hello"}]},
            )
            assert r.status_code == 403


def test_openai_input_limits_and_empty_messages() -> None:
    c, _, _ = _build_client(openai_compat_enabled=True)
    with c:
        # Empty user text -> 400
        r_empty = c.post(
            "/v1/chat/completions",
            headers=AUTH_HEADERS,
            json={"model": "lektor-fix", "messages": [{"role": "user", "content": "   "}]},
        )
        assert r_empty.status_code == 400

        # Oversized input -> 413 (default max_input_chars = 8000)
        huge = "a" * 8500
        r_big = c.post(
            "/v1/chat/completions",
            headers=AUTH_HEADERS,
            json={"model": "lektor-fix", "messages": [{"role": "user", "content": huge}]},
        )
        assert r_big.status_code == 413

        # OpenAI multimodal text-parts array format is supported cleanly
        r_parts = c.post(
            "/v1/chat/completions",
            headers=AUTH_HEADERS,
            json={
                "model": "lektor-chat",
                "messages": [
                    {
                        "role": "user",
                        "content": [
                            {"type": "text", "text": "Part one"},
                            {"type": "text", "text": "Part two"},
                        ],
                    }
                ],
            },
        )
        assert r_parts.status_code == 200
        assert r_parts.json()["choices"][0]["message"]["content"] == "Fixed cleanly."


def test_openai_zero_pii_logging(caplog: pytest.LogCaptureFixture) -> None:
    """SEC-03: Neither user input nor LLM output may ever appear in gateway logs."""
    sentinel_in = "TOP_SECRET_USER_DRAFT_99182"
    sentinel_out = "TOP_SECRET_REPLY_77319"
    primary = FakeLLMProvider(
        provider_id="self-hosted",
        label="Self-Hosted AI",
        model="qwen2.5:7b-instruct",
        reply=sentinel_out,
    )
    registry = ProviderRegistry(providers={"self-hosted": primary}, default_id="self-hosted")
    settings = Settings(
        api_key=SecretStr("test-secret-key"),
        default_provider="self-hosted",
        openai_compat_enabled=True,
        enable_harper=False,
        languagetool_url=None,
    )
    app = create_app(settings=settings, registry=registry)
    with caplog.at_level(logging.DEBUG), TestClient(app) as c:
        r = c.post(
            "/v1/chat/completions",
            headers=AUTH_HEADERS,
            json={"model": "lektor-chat", "messages": [{"role": "user", "content": sentinel_in}]},
        )
        assert r.status_code == 200
        assert r.json()["choices"][0]["message"]["content"] == sentinel_out

    joined_logs = "\n".join(rec.getMessage() for rec in caplog.records)
    assert sentinel_in not in joined_logs
    assert sentinel_out not in joined_logs


def test_pwa_app_security_headers_and_lock_guard(client: TestClient) -> None:
    """SEC-06: /app enforces CSP, framing headers, and blocks closing settings while locked."""
    r = client.get("/app")
    assert r.status_code == 200
    assert r.headers.get("x-frame-options") == "DENY"
    assert "default-src 'self'" in (r.headers.get("content-security-policy") or "")
    assert "if (!open && !state.connected)" in r.text


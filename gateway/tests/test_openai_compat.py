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
    """SEC-06 & perf: /app enforces CSP, ETag 304 caching, lock guard, and dark-safe pills."""
    r = client.get("/app")
    assert r.status_code == 200
    assert r.headers.get("x-frame-options") == "DENY"
    csp = r.headers.get("content-security-policy") or ""
    assert "default-src 'self'" in csp
    assert "script-src 'self';" in csp
    assert "@media (prefers-color-scheme: light)" not in r.text
    etag = r.headers.get("etag")
    assert etag
    assert client.get("/app", headers={"If-None-Match": etag}).status_code == 304

    r_js = client.get("/app/app.js")
    assert r_js.status_code == 200
    assert "if (!open && !state.connected)" in r_js.text
    js_etag = r_js.headers.get("etag")
    assert js_etag
    assert client.get("/app/app.js", headers={"If-None-Match": js_etag}).status_code == 304


def test_languages_capabilities_and_deepl_bengali_fallback() -> None:
    primary = FakeLLMProvider(
        provider_id="self-hosted",
        label="Self-Hosted AI",
        model="qwen2.5:7b-instruct",
        reply="আমি আজকে মিটিংয়ে যাচ্ছি।",
    )
    registry = ProviderRegistry(providers={"self-hosted": primary}, default_id="self-hosted")
    settings = Settings(
        api_key=SecretStr("test-secret-key"),
        default_provider="self-hosted",
        translate_provider="deepl",
        deepl_api_key=SecretStr("fake-key:fx"),
        enable_harper=False,
        languagetool_url=None,
    )
    app = create_app(settings=settings, registry=registry)
    with TestClient(app) as c:
        langs = {item["code"]: item for item in c.get("/v1/languages", headers=AUTH_HEADERS).json()}
        assert langs["en"]["supports_deepl"] is True
        assert langs["en"]["supports_harper"] is True
        assert langs["bn"]["supports_deepl"] is False
        assert langs["bn"]["supports_languagetool"] is False
        assert langs["bn"]["supports_harper"] is False

        # Server-routed DeepL gracefully falls back to default LLM for Bengali
        r_fb = c.post(
            "/v1/rewrite",
            headers=AUTH_HEADERS,
            json={
                "text": "I am going to the meeting today.",
                "mode": "translate",
                "language": "bn",
                "language_pair": ["en", "bn"],
            },
        )
        assert r_fb.status_code == 200
        data = r_fb.json()
        assert data["provider"] == "self-hosted"
        assert data["fallback_from"] == "deepl"

        # Explicitly pinning provider="deepl" returns a clear unsupported-language message
        r_pin = c.post(
            "/v1/rewrite",
            headers=AUTH_HEADERS,
            json={
                "text": "I am going to the meeting today.",
                "mode": "translate",
                "language": "bn",
                "provider": "deepl",
            },
        )
        assert r_pin.status_code == 502
        assert "Bengali" in r_pin.json()["detail"]


def test_security_pre_parse_body_cap_and_proxy_rate_limiting() -> None:
    """S1 & S2: Enforce pre-parse Content-Length 413 cap and safe X-Forwarded-For handling."""
    primary = FakeLLMProvider(provider_id="self-hosted", label="Self-Hosted", model="q", reply="ok")
    registry = ProviderRegistry(providers={"self-hosted": primary}, default_id="self-hosted")
    settings = Settings(
        api_key=SecretStr("test-secret-key"),
        default_provider="self-hosted",
        max_request_body_bytes=4096,
        rate_limit_rpm=2,
        trust_proxy=False,
        enable_harper=False,
        languagetool_url=None,
    )
    app = create_app(settings=settings, registry=registry)
    with TestClient(app) as c:
        # S2: Oversized body rejected with 413 before JSON parsing
        r_413 = c.post(
            "/v1/rewrite",
            headers=AUTH_HEADERS,
            content=b"{" + b"a" * 5000 + b"}",
        )
        assert r_413.status_code == 413

        # S1 (trust_proxy=False): Spoofing X-Forwarded-For MUST NOT bypass rate limit
        h1 = {**AUTH_HEADERS, "X-Forwarded-For": "1.1.1.1"}
        h2 = {**AUTH_HEADERS, "X-Forwarded-For": "2.2.2.2"}
        h3 = {**AUTH_HEADERS, "X-Forwarded-For": "3.3.3.3"}
        assert c.get("/v1/modes", headers=h1).status_code == 200
        assert c.get("/v1/modes", headers=h2).status_code == 200
        assert c.get("/v1/modes", headers=h3).status_code == 429

    # S1 (trust_proxy=True): Distinct X-Forwarded-For IPs get independent buckets
    settings_proxy = Settings(
        api_key=SecretStr("test-secret-key"),
        default_provider="self-hosted",
        rate_limit_rpm=1,
        trust_proxy=True,
        enable_harper=False,
        languagetool_url=None,
    )
    app_proxy = create_app(settings=settings_proxy, registry=registry)
    with TestClient(app_proxy) as c_p:
        ip_a = {**AUTH_HEADERS, "X-Forwarded-For": "10.0.0.1"}
        ip_b = {**AUTH_HEADERS, "X-Forwarded-For": "10.0.0.2"}
        assert c_p.get("/v1/modes", headers=ip_a).status_code == 200
        assert c_p.get("/v1/modes", headers=ip_a).status_code == 429
        assert c_p.get("/v1/modes", headers=ip_b).status_code == 200


def test_pwa_apple_touch_icon_png(client: TestClient) -> None:
    r = client.get("/app/apple-touch-icon.png")
    assert r.status_code == 200
    assert r.headers["content-type"] == "image/png"
    assert r.content.startswith(b"\x89PNG\r\n\x1a\n")


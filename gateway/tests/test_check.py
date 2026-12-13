import httpx
from fastapi.testclient import TestClient
from pydantic import SecretStr

from lektor_gateway.config import Settings
from lektor_gateway.domain.models import CheckRequest, LanguageCode
from lektor_gateway.main import create_app
from lektor_gateway.services.grammar_checker import (
    GrammarCheckService,
    looks_likely_german,
    parse_harper_json,
    parse_languagetool_json,
)


def test_parse_harper_json_with_emoji_utf16_offsets() -> None:
    text = "🚀 I waited since 3 hours."
    raw = """
    [
      {
        "file": "sample.txt",
        "lint_count": 1,
        "lints": [
          {
            "rule": "SinceDuration",
            "kind": "Miscellaneous",
            "span": {"char_start": 11, "char_end": 24},
            "message": "Use 'for' instead of 'since'.",
            "suggestions": ["Replace with: “for 3 hours”"],
            "matched_text": "since 3 hours"
          }
        ]
      }
    ]
    """
    hints = parse_harper_json(raw, text)
    assert len(hints) == 1
    hint = hints[0]
    assert hint.original == "since 3 hours"
    assert hint.suggestion == "for 3 hours"
    assert hint.is_auto_fixable is True
    assert hint.offset == 11
    # Emoji 🚀 takes 2 UTF-16 code units, so utf16_offset shifts by +1
    assert hint.utf16_offset == 12
    assert hint.utf16_length == 13


def test_parse_languagetool_json_german_and_english() -> None:
    text = "Ich glaube das es regnet."
    payload = {
        "matches": [
            {
                "message": "Mögliche Verwechslung von 'das' und 'dass'.",
                "shortMessage": "das/dass",
                "offset": 11,
                "length": 3,
                "replacements": [{"value": "dass"}],
                "rule": {"id": "DAS_DASS", "issueType": "grammar"},
            }
        ]
    }
    hints = parse_languagetool_json(payload, text)
    assert len(hints) == 1
    assert hints[0].original == "das"
    assert hints[0].suggestion == "dass"
    assert hints[0].kind == "grammar"
    assert hints[0].rule == "DAS_DASS"
    assert looks_likely_german(text) is True
    assert looks_likely_german("I waited since 3 hours for this update.") is False


async def test_languagetool_service_returns_hints() -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        assert request.url.path == "/v2/check"
        return httpx.Response(
            200,
            json={
                "matches": [
                    {
                        "message": "Use 'an' before a vowel sound.",
                        "shortMessage": "Article",
                        "offset": 6,
                        "length": 1,
                        "replacements": [{"value": "an"}],
                        "rule": {"id": "EN_A_VS_AN", "issueType": "grammar"},
                    }
                ]
            },
        )

    transport = httpx.MockTransport(handler)
    async with httpx.AsyncClient(transport=transport) as client:
        cfg = Settings(
            languagetool_url="http://lt.local:8010",
            enable_harper=False,
            api_key=None,
        )
        svc = GrammarCheckService(settings=cfg, http_client=client)
        res = await svc.check(CheckRequest(text="I ate a apple.", language=LanguageCode.EN))
        assert res.engine == "languagetool"
        assert len(res.hints) == 1
        assert res.hints[0].suggestion == "an"

        # Protected terms suppress matching hints cleanly (case-insensitive)
        suppressed = await svc.check(
            CheckRequest(text="I ate a apple.", language=LanguageCode.EN, protected_terms=["A"])
        )
        assert suppressed.hints == []


def test_check_endpoint_auth_and_graceful_none() -> None:
    cfg = Settings(
        api_key=SecretStr("secret-token"),
        languagetool_url=None,
        enable_harper=False,
        max_input_chars=120,
    )
    app = create_app(settings=cfg)
    with TestClient(app) as client:
        # Missing auth -> 401
        resp = client.post("/v1/check", json={"text": "Hello world."})
        assert resp.status_code == 401

        # Authorized with no engines enabled -> clean 200 with engine="none"
        resp = client.post(
            "/v1/check",
            headers={"Authorization": "Bearer secret-token"},
            json={"text": "Hello world.", "language": "en"},
        )
        assert resp.status_code == 200
        body = resp.json()
        assert body["engine"] == "none"
        assert body["hints"] == []

        # Over max_input_chars -> 413
        resp = client.post(
            "/v1/check",
            headers={"Authorization": "Bearer secret-token"},
            json={"text": "x" * 150, "language": "en"},
        )
        assert resp.status_code == 413

from lektor_gateway.domain.models import FormalityLevel, LanguageCode, RewriteMode
from lektor_gateway.domain.prompts import build_system_prompt


def test_auto_language_prevents_translation() -> None:
    prompt, temp = build_system_prompt(
        mode=RewriteMode.FIX_GRAMMAR,
        preserve_formatting=True,
        language=LanguageCode.AUTO,
    )
    assert temp == 0.1
    assert "SAME language" in prompt
    assert "Never translate" in prompt
    assert "Sie" in prompt


def test_german_formal_enforces_sie_and_rechtschreibung() -> None:
    prompt, _ = build_system_prompt(
        mode=RewriteMode.PROFESSIONAL,
        preserve_formatting=True,
        language=LanguageCode.DE,
        formality=FormalityLevel.FORMAL,
    )
    assert "Neue deutsche Rechtschreibung" in prompt
    assert "formal 'Sie'" in prompt


def test_german_informal_enforces_du() -> None:
    prompt, _ = build_system_prompt(
        mode=RewriteMode.CASUAL,
        preserve_formatting=False,
        language=LanguageCode.DE,
        formality=FormalityLevel.INFORMAL,
    )
    assert "informal 'du'" in prompt
    assert "Markdown" not in prompt


def test_academic_mode_prompt() -> None:
    prompt, temp = build_system_prompt(
        mode=RewriteMode.ACADEMIC,
        preserve_formatting=True,
        language=LanguageCode.EN,
    )
    assert temp == 0.2
    assert "academic register" in prompt

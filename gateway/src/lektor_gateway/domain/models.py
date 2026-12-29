from enum import StrEnum
from typing import Literal

from pydantic import BaseModel, Field


class RewriteMode(StrEnum):
    FIX_GRAMMAR = "fix_grammar"
    REPHRASE = "rephrase"
    IMPROVE_CLARITY = "improve_clarity"
    CONCISE = "concise"
    PROFESSIONAL = "professional"
    CASUAL = "casual"
    ACADEMIC = "academic"
    TRANSLATE = "translate"


class LanguageCode(StrEnum):
    AUTO = "auto"
    EN = "en"
    DE = "de"
    FR = "fr"
    ES = "es"
    IT = "it"
    NL = "nl"
    PT = "pt"
    PL = "pl"
    SV = "sv"
    TR = "tr"
    BN = "bn"


class FormalityLevel(StrEnum):
    """Especially important for German (Sie vs. du) and formal/informal registers."""

    AUTO = "auto"
    FORMAL = "formal"
    INFORMAL = "informal"


class DiffOp(BaseModel):
    op: Literal["equal", "delete", "insert"]
    text: str


class ModeInfo(BaseModel):
    id: RewriteMode
    label: str
    description: str


class LanguageInfo(BaseModel):
    code: LanguageCode
    name: str
    native_name: str = ""
    supports_deepl: bool = True
    deepl_supports_formality: bool = False
    supports_languagetool: bool = True
    supports_harper: bool = False


class ProviderInfo(BaseModel):
    id: str
    label: str
    model: str
    is_default: bool
    translate_only: bool = False


class RewriteRequest(BaseModel):
    text: str = Field(..., min_length=1, description="Original text to correct or rewrite.")
    mode: RewriteMode = Field(default=RewriteMode.FIX_GRAMMAR)
    language: LanguageCode = Field(
        default=LanguageCode.AUTO,
        description=(
            "Input/output language; 'auto' preserves input language on edit or swaps pair on "
            "translate."
        ),
    )
    language_pair: tuple[LanguageCode, LanguageCode] | None = Field(
        default=None,
        description=(
            "Optional [primary, secondary] language pair for Auto translation (default EN <-> DE)."
        ),
    )
    formality: FormalityLevel = Field(
        default=FormalityLevel.AUTO,
        description="Register control; for German enforces 'Sie' (formal) vs 'du' (informal).",
    )
    provider: str | None = Field(
        default=None,
        description=(
            "Optional provider override (self-hosted, gemini, openai, claude, mistral, deepl)."
        ),
    )
    preserve_formatting: bool = Field(
        default=True,
        description="Keep original line breaks, markdown, and list structure.",
    )
    explain: bool = Field(
        default=False,
        description="When true, include 1-3 brief bullets explaining key grammar/style edits.",
    )
    instruction: str | None = Field(
        default=None,
        max_length=240,
        description="Optional short editing instruction (e.g. 'turn into 3 bullets').",
    )
    protected_terms: list[str] = Field(
        default_factory=list,
        max_length=50,
        description=(
            "Brand names or technical terms preserved verbatim (never altered or translated)."
        ),
    )


class RewriteResponse(BaseModel):
    request_id: str
    mode: RewriteMode
    language: LanguageCode
    provider: str
    fallback_from: str | None = None
    model: str
    original_text: str
    rewritten_text: str
    changed: bool
    diffs: list[DiffOp]
    explanations: list[str] = Field(default_factory=list)
    latency_ms: int


class HealthResponse(BaseModel):
    status: Literal["ok", "degraded"]
    version: str
    default_provider: str | None = None
    upstream_llm: str | None = None


class CheckRequest(BaseModel):
    text: str = Field(..., min_length=1, description="Text to check with local offline grammar.")
    language: LanguageCode = Field(default=LanguageCode.AUTO)
    protected_terms: list[str] = Field(
        default_factory=list,
        max_length=50,
        description="Optional glossary terms suppressed from spelling/grammar hints.",
    )


class GrammarHint(BaseModel):
    offset: int
    length: int
    utf16_offset: int
    utf16_length: int
    original: str
    suggestion: str
    message: str
    kind: Literal["spelling", "grammar", "style"] = "grammar"
    rule: str = ""
    is_auto_fixable: bool = True


class CheckResponse(BaseModel):
    engine: Literal["languagetool", "harper", "none"]
    hints: list[GrammarHint] = Field(default_factory=list)
    latency_ms: int = 0

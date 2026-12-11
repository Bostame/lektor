from enum import StrEnum
from typing import Literal

from pydantic import BaseModel, Field


class RewriteMode(StrEnum):
    FIX_GRAMMAR = "fix_grammar"
    IMPROVE_CLARITY = "improve_clarity"
    CONCISE = "concise"
    PROFESSIONAL = "professional"
    CASUAL = "casual"
    ACADEMIC = "academic"


class LanguageCode(StrEnum):
    AUTO = "auto"
    EN = "en"
    DE = "de"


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


class ProviderInfo(BaseModel):
    id: str
    label: str
    model: str
    is_default: bool


class RewriteRequest(BaseModel):
    text: str = Field(..., min_length=1, description="Original text to correct or rewrite.")
    mode: RewriteMode = Field(default=RewriteMode.FIX_GRAMMAR)
    language: LanguageCode = Field(
        default=LanguageCode.AUTO,
        description="Input/output language; 'auto' detects EN/DE and never translates.",
    )
    formality: FormalityLevel = Field(
        default=FormalityLevel.AUTO,
        description="Register control; for German enforces 'Sie' (formal) vs 'du' (informal).",
    )
    provider: str | None = Field(
        default=None,
        description="Optional provider override (homelab, gemini, openai, claude, mistral).",
    )
    preserve_formatting: bool = Field(
        default=True,
        description="Keep original line breaks, markdown, and list structure.",
    )


class RewriteResponse(BaseModel):
    request_id: str
    mode: RewriteMode
    language: LanguageCode
    provider: str
    model: str
    original_text: str
    rewritten_text: str
    changed: bool
    diffs: list[DiffOp]
    latency_ms: int


class HealthResponse(BaseModel):
    status: Literal["ok", "degraded"]
    version: str
    default_provider: str | None = None
    upstream_llm: str | None = None

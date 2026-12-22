from functools import lru_cache

from pydantic import Field, SecretStr
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    """12-factor typed configuration loaded from environment variables."""

    model_config = SettingsConfigDict(
        env_prefix="LEKTOR_",
        env_file=(".env", "../.env"),
        env_file_encoding="utf-8",
        extra="ignore",
    )

    # Server (defaults to loopback for safety; Docker overrides to 0.0.0.0)
    host: str = "127.0.0.1"
    port: int = Field(default=8090, ge=1, le=65535)
    log_level: str = "INFO"

    # Security
    api_key: SecretStr | None = Field(
        default=None,
        description="Bearer token for /v1/* and /mcp. None disables auth (local dev only).",
    )

    # Active default provider ("self-hosted", "gemini", "openai", "claude", "mistral")
    # Note: legacy "homelab" is accepted as an alias for "self-hosted".
    default_provider: str = "self-hosted"
    # Optional fallback provider when default_provider is unreachable (e.g., sleeping GPU host).
    # Never triggers if the caller explicitly pins a specific provider on the request.
    fallback_provider: str | None = None

    # Optional per-pillar default routing overrides (e.g. local for Fix, Claude for Rewrite,
    # DeepL for Translate). Request-level `provider` still takes precedence when explicitly set.
    fix_provider: str | None = None
    rewrite_provider: str | None = None
    translate_provider: str | None = None

    # Common HTTP settings for all AI providers
    llm_timeout_seconds: float = Field(default=25.0, gt=0.5, le=120.0)
    llm_connect_timeout_seconds: float = Field(default=2.0, gt=0.2, le=30.0)
    llm_max_retries: int = Field(default=2, ge=0, le=5)

    # 1. Self-Hosted AI (Ollama / vLLM / llama.cpp — OpenAI-compatible)
    llm_base_url: str = "http://localhost:11434/v1"
    llm_api_key: SecretStr = SecretStr("ollama")
    llm_model: str = "qwen2.5:7b-instruct"
    # Optional comma-separated additional models hosted on the same self-hosted server
    # (e.g. "qwen3:4b-instruct") exposed in /v1/providers as "self-hosted:<slug>" so
    # macOS, Browser, and Phone /app clients can switch between models on demand.
    llm_extra_models: str = ""

    # 2. Google Gemini API (OpenAI-compatible endpoint)
    gemini_api_key: SecretStr | None = None
    gemini_base_url: str = "https://generativelanguage.googleapis.com/v1beta/openai"
    gemini_model: str = "gemini-3.5-flash-lite"

    # 3. OpenAI / Codex API
    openai_api_key: SecretStr | None = None
    openai_base_url: str = "https://api.openai.com/v1"
    openai_model: str = "gpt-4o-mini"

    # 4. Anthropic Claude API (native /v1/messages)
    anthropic_api_key: SecretStr | None = None
    anthropic_base_url: str = "https://api.anthropic.com"
    anthropic_model: str = "claude-3-5-haiku-latest"

    # 5. Mistral API (OpenAI-compatible — strong for German & European languages)
    mistral_api_key: SecretStr | None = None
    mistral_base_url: str = "https://api.mistral.ai/v1"
    mistral_model: str = "mistral-small-latest"

    # 6. DeepL Translate API (optional dedicated EN <-> DE translator; Free :fx or Pro key)
    deepl_api_key: SecretStr | None = None

    # Guardrails
    max_input_chars: int = Field(default=8000, ge=100, le=50000)
    max_request_body_bytes: int = Field(default=131_072, ge=4096, le=2_097_152)
    rate_limit_rpm: int = Field(default=60, ge=1, le=10000)
    trust_proxy: bool = Field(
        default=False,
        description="Trust leftmost X-Forwarded-For IP for rate limiting behind Caddy/Nginx.",
    )

    # Optional OpenAI-compatible general chat passthrough on POST /v1/chat/completions
    # (for third-party apps like eM Client, Raycast, or Obsidian that send their own prompts).
    # Virtual Lektor writing models (lektor-fix, lektor-formal, lektor-translate, ...) are always
    # available under Bearer auth; enable this flag to also allow general chat passthrough.
    openai_compat_enabled: bool = False

    # Optional Tier-2 offline grammar engines (/v1/check — zero cloud calls, zero PII logs)
    languagetool_url: str | None = None
    languagetool_timeout_seconds: float = Field(default=3.0, gt=0.2, le=15.0)
    enable_harper: bool = True

    cors_allow_origins: list[str] = Field(
        default_factory=lambda: ["http://127.0.0.1", "http://localhost"],
        description="Allowed CORS origins for browser clients (extensions use host_permissions).",
    )


@lru_cache(maxsize=1)
def get_settings() -> Settings:
    return Settings()

import pytest
from fastapi.testclient import TestClient
from pydantic import SecretStr

from lektor_gateway.config import Settings
from lektor_gateway.main import create_app
from lektor_gateway.services.llm_client import LLMProvider, ProviderRegistry


class FakeLLMProvider(LLMProvider):
    def __init__(
        self,
        provider_id: str = "self-hosted",
        label: str = "Self-Hosted AI",
        model: str = "fake-7b",
        reply: str = "I went to the store yesterday and bought milk.",
        healthy: bool = True,
    ) -> None:
        self._provider_id = provider_id
        self._label = label
        self._model = model
        self._reply = reply
        self._healthy = healthy
        self.last_system_prompt: str | None = None
        self.last_user_text: str | None = None
        self.last_temperature: float | None = None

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
        self.last_system_prompt = system_prompt
        self.last_user_text = user_text
        self.last_temperature = temperature
        return self._reply

    async def health_check(self) -> bool:
        return self._healthy

    async def close(self) -> None:
        return None


@pytest.fixture
def fake_providers() -> dict[str, FakeLLMProvider]:
    return {
        "self-hosted": FakeLLMProvider(
            provider_id="self-hosted",
            label="Self-Hosted AI",
            model="qwen2.5:7b-instruct",
            reply="I went to the store yesterday and bought milk.",
        ),
        "gemini": FakeLLMProvider(
            provider_id="gemini",
            label="Google Gemini",
            model="gemini-2.5-flash",
            reply="Ich bin gestern in den Laden gegangen und habe Milch gekauft.",
        ),
    }


@pytest.fixture
def client(fake_providers: dict[str, FakeLLMProvider]) -> TestClient:
    settings = Settings(
        api_key=SecretStr("test-secret-key"),
        max_input_chars=500,
        rate_limit_rpm=100,
    )
    registry = ProviderRegistry(providers=fake_providers, default_id="self-hosted")
    app = create_app(settings=settings, registry=registry)
    with TestClient(app) as c:
        yield c

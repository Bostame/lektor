import hmac
from typing import Annotated

from fastapi import Depends, HTTPException, Request, Security, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from lektor_gateway.config import Settings
from lektor_gateway.services.grammar_checker import GrammarCheckService
from lektor_gateway.services.llm_client import ProviderRegistry
from lektor_gateway.services.rewriter import RewriteService

_bearer = HTTPBearer(auto_error=False)


def get_app_settings(request: Request) -> Settings:
    return request.app.state.settings  # type: ignore[no-any-return]


def get_provider_registry(request: Request) -> ProviderRegistry:
    return request.app.state.registry  # type: ignore[no-any-return]


def get_rewrite_service(request: Request) -> RewriteService:
    return request.app.state.rewriter  # type: ignore[no-any-return]


def get_grammar_checker(request: Request) -> GrammarCheckService:
    return request.app.state.checker  # type: ignore[no-any-return]


async def verify_api_key(
    settings: Annotated[Settings, Depends(get_app_settings)],
    credentials: Annotated[HTTPAuthorizationCredentials | None, Security(_bearer)],
) -> None:
    """Constant-time Bearer token authentication."""
    if settings.api_key is None:
        return  # Auth explicitly disabled for local development

    expected = settings.api_key.get_secret_value().strip()
    if not expected:
        return

    if credentials is None or credentials.scheme.lower() != "bearer":
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Missing Bearer API key.",
            headers={"WWW-Authenticate": "Bearer"},
        )

    if not hmac.compare_digest(
        credentials.credentials.encode("utf-8"),
        expected.encode("utf-8"),
    ):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid API key.",
            headers={"WWW-Authenticate": "Bearer"},
        )

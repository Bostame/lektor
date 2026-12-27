import time
from typing import Annotated

from fastapi import APIRouter, Depends, Response, status

from lektor_gateway import __version__
from lektor_gateway.api.deps import get_app_settings, get_provider_registry
from lektor_gateway.config import Settings
from lektor_gateway.domain.models import HealthResponse
from lektor_gateway.services.llm_client import ProviderRegistry

router = APIRouter(tags=["health"])

_READYZ_CACHE_TTL_SEC = 15.0
_readyz_cache: dict[str, tuple[float, bool]] = {}


@router.get("/")
async def root(
    settings: Annotated[Settings, Depends(get_app_settings)],
) -> dict[str, object]:
    """Friendly root landing endpoint so visiting http://127.0.0.1:8090/ never returns 404."""
    auth_enabled = bool(settings.api_key and settings.api_key.get_secret_value().strip())
    endpoints: dict[str, str] = {
        "app": "/app",
        "health": "/healthz",
        "readiness": "/readyz",
        "providers": "/v1/providers",
        "modes": "/v1/modes",
        "check": "/v1/check",
        "rewrite": "/v1/rewrite",
        "rewrite_plain": "/v1/rewrite/plain",
        "mcp": "/mcp",
    }
    if not auth_enabled:
        endpoints["docs"] = "/docs"
    return {
        "service": "Lektor Gateway",
        "version": __version__,
        "status": "ok",
        "endpoints": endpoints,
    }


@router.get("/healthz", response_model=HealthResponse)
async def liveness() -> HealthResponse:
    """Process liveness probe (never calls upstream dependencies)."""
    return HealthResponse(status="ok", version=__version__)


@router.get("/readyz", response_model=HealthResponse)
async def readiness(
    response: Response,
    registry: Annotated[ProviderRegistry, Depends(get_provider_registry)],
) -> HealthResponse:
    """Readiness probe verifying connectivity to the default AI provider (short TTL cache)."""
    default_provider = registry.get()
    cache_key = f"{id(registry)}:{default_provider.provider_id}"
    now = time.monotonic()
    cached = _readyz_cache.get(cache_key)
    if cached is not None and (now - cached[0]) < _READYZ_CACHE_TTL_SEC:
        healthy = cached[1]
    else:
        healthy = await default_provider.health_check()
        if len(_readyz_cache) > 64:
            _readyz_cache.clear()
        _readyz_cache[cache_key] = (now, healthy)
    if not healthy:
        response.status_code = status.HTTP_503_SERVICE_UNAVAILABLE
        return HealthResponse(
            status="degraded",
            version=__version__,
            default_provider=default_provider.provider_id,
            upstream_llm="unreachable",
        )
    return HealthResponse(
        status="ok",
        version=__version__,
        default_provider=default_provider.provider_id,
        upstream_llm="reachable",
    )

from typing import Annotated

from fastapi import APIRouter, Depends, Response, status

from lektor_gateway import __version__
from lektor_gateway.api.deps import get_provider_registry
from lektor_gateway.domain.models import HealthResponse
from lektor_gateway.services.llm_client import ProviderRegistry

router = APIRouter(tags=["health"])


@router.get("/")
async def root() -> dict[str, object]:
    """Friendly root landing endpoint so visiting http://127.0.0.1:8090/ never returns 404."""
    return {
        "service": "Lektor Gateway",
        "version": __version__,
        "status": "ok",
        "endpoints": {
            "app": "/app",
            "docs": "/docs",
            "health": "/healthz",
            "readiness": "/readyz",
            "providers": "/v1/providers",
            "modes": "/v1/modes",
            "check": "/v1/check",
            "rewrite": "/v1/rewrite",
            "rewrite_plain": "/v1/rewrite/plain",
            "mcp": "/mcp",
        },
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
    """Readiness probe verifying connectivity to the default AI provider."""
    default_provider = registry.get()
    healthy = await default_provider.health_check()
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

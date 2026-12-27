import asyncio
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from lektor_gateway import __version__
from lektor_gateway.api.routes_check import router as check_router
from lektor_gateway.api.routes_health import router as health_router
from lektor_gateway.api.routes_openai import router as openai_router
from lektor_gateway.api.routes_rewrite import router as rewrite_router
from lektor_gateway.api.routes_web import router as web_router
from lektor_gateway.config import Settings, get_settings
from lektor_gateway.core.errors import LektorError, lektor_error_handler
from lektor_gateway.core.logging import configure_logging, request_id_ctx
from lektor_gateway.core.middleware import RequestContextMiddleware
from lektor_gateway.mcp.http_router import router as mcp_router
from lektor_gateway.mcp.server import LektorMCPServer
from lektor_gateway.services.grammar_checker import GrammarCheckService
from lektor_gateway.services.llm_client import (
    ProviderRegistry,
    auto_discover_self_hosted_models,
    build_provider_registry,
)
from lektor_gateway.services.rewriter import RewriteService


def create_app(
    settings: Settings | None = None,
    registry: ProviderRegistry | None = None,
) -> FastAPI:
    """Application factory supporting clean dependency injection for production and testing."""
    cfg = settings or get_settings()
    configure_logging(cfg.log_level)

    @asynccontextmanager
    async def lifespan(app: FastAPI) -> AsyncIterator[None]:
        reg = registry or build_provider_registry(cfg)
        rewriter = RewriteService(registry=reg, settings=cfg)
        checker = GrammarCheckService(settings=cfg)
        app.state.settings = cfg
        app.state.registry = reg
        app.state.rewriter = rewriter
        app.state.checker = checker
        app.state.mcp = LektorMCPServer(rewriter=rewriter, registry=reg)
        # Non-blocking connection warm-up + optional auto-discovery of extra local models.
        async def _startup_tasks() -> None:
            await auto_discover_self_hosted_models(cfg, reg)
            await reg.get().health_check()

        warmup_task = asyncio.create_task(_startup_tasks())
        try:
            yield
        finally:
            warmup_task.cancel()
            try:
                await warmup_task
            except asyncio.CancelledError:
                pass
            await rewriter.close()
            await checker.close()
            await reg.close_all()

    # Hide interactive OpenAPI/Swagger endpoints automatically whenever Bearer auth is active.
    auth_enabled = bool(cfg.api_key and cfg.api_key.get_secret_value().strip())
    app = FastAPI(
        title="Lektor Gateway",
        version=__version__,
        description="Self-hosted enterprise AI writing gateway (EN + DE, multi-provider, MCP).",
        docs_url=None if auth_enabled else "/docs",
        redoc_url=None if auth_enabled else "/redoc",
        openapi_url=None if auth_enabled else "/openapi.json",
        lifespan=lifespan,
    )

    # Register RequestContextMiddleware before CORSMiddleware so CORS runs outermost
    # (ensuring 413/429 responses carry Access-Control-Allow-Origin headers).
    app.add_middleware(
        RequestContextMiddleware,
        rate_limit_rpm=cfg.rate_limit_rpm,
        trust_proxy=cfg.trust_proxy,
        max_request_body_bytes=cfg.max_request_body_bytes,
    )
    app.add_middleware(
        CORSMiddleware,
        allow_origins=cfg.cors_allow_origins,
        allow_origin_regex=r"^(chrome-extension|moz-extension)://.*$",
        allow_methods=["GET", "POST", "OPTIONS"],
        allow_headers=["Authorization", "Content-Type", "X-Request-ID"],
    )
    app.add_exception_handler(LektorError, lektor_error_handler)  # type: ignore[arg-type]

    @app.exception_handler(RequestValidationError)
    async def validation_error_handler(
        _request: Request, exc: RequestValidationError
    ) -> JSONResponse:
        """Zero-PII 422 handler: never echo raw user input back in validation errors (SEC-03)."""
        sanitized = [
            {"loc": err.get("loc"), "msg": err.get("msg"), "type": err.get("type")}
            for err in exc.errors()
        ]
        return JSONResponse(
            status_code=422,
            media_type="application/problem+json",
            content={
                "type": "urn:lektor:error:validation-error",
                "title": "Validation Error",
                "status": 422,
                "detail": "Request payload failed validation.",
                "request_id": request_id_ctx.get(),
                "errors": sanitized,
            },
        )

    app.include_router(health_router)
    app.include_router(web_router)
    app.include_router(rewrite_router)
    app.include_router(openai_router)
    app.include_router(check_router)
    app.include_router(mcp_router)
    return app

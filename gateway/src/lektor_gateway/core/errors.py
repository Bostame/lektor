from fastapi import Request
from fastapi.responses import JSONResponse

from lektor_gateway.core.logging import request_id_ctx


class LektorError(Exception):
    """Base domain/application error serialized as RFC 7807 Problem Details."""

    def __init__(
        self,
        *,
        status_code: int,
        error_type: str,
        title: str,
        detail: str,
    ) -> None:
        super().__init__(detail)
        self.status_code = status_code
        self.error_type = error_type
        self.title = title
        self.detail = detail


class UpstreamLLMError(LektorError):
    def __init__(self, detail: str = "Upstream AI backend is unavailable or timed out.") -> None:
        super().__init__(
            status_code=502,
            error_type="urn:lektor:error:upstream-llm",
            title="Upstream LLM Error",
            detail=detail,
        )


class InputTooLongError(LektorError):
    def __init__(self, max_chars: int) -> None:
        super().__init__(
            status_code=413,
            error_type="urn:lektor:error:input-too-long",
            title="Input Too Long",
            detail=f"Text exceeds maximum allowed length of {max_chars} characters.",
        )


class RateLimitExceededError(LektorError):
    def __init__(self) -> None:
        super().__init__(
            status_code=429,
            error_type="urn:lektor:error:rate-limited",
            title="Rate Limit Exceeded",
            detail="Too many requests. Please slow down and try again.",
        )


async def lektor_error_handler(_: Request, exc: LektorError) -> JSONResponse:
    return JSONResponse(
        status_code=exc.status_code,
        media_type="application/problem+json",
        content={
            "type": exc.error_type,
            "title": exc.title,
            "status": exc.status_code,
            "detail": exc.detail,
            "request_id": request_id_ctx.get(),
        },
    )

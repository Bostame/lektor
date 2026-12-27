import logging
import re
import time
import uuid
from collections import defaultdict
from collections.abc import Awaitable, Callable
from dataclasses import dataclass

from fastapi import Request, Response
from starlette.middleware.base import BaseHTTPMiddleware
from starlette.requests import ClientDisconnect
from starlette.responses import JSONResponse

from lektor_gateway.core.logging import request_id_ctx

logger = logging.getLogger("lektor.http")
_REQUEST_ID_RE = re.compile(r"^[A-Za-z0-9._-]{1,64}$")


@dataclass
class _Bucket:
    tokens: float
    last_refill: float


class TokenBucketRateLimiter:
    """In-memory per-client token-bucket rate limiter."""

    def __init__(self, rpm: int) -> None:
        self.capacity = float(max(1, rpm))
        self.refill_per_sec = self.capacity / 60.0
        self._buckets: dict[str, _Bucket] = defaultdict(
            lambda: _Bucket(tokens=self.capacity, last_refill=time.monotonic())
        )

    def allow(self, client_key: str) -> bool:
        now = time.monotonic()
        if len(self._buckets) > 4096:
            stale_keys = [k for k, b in self._buckets.items() if (now - b.last_refill) > 120.0]
            for k in stale_keys:
                del self._buckets[k]
            if len(self._buckets) > 4096:
                oldest = sorted(self._buckets.items(), key=lambda kv: kv[1].last_refill)
                for k, _ in oldest[: len(self._buckets) - 2048]:
                    del self._buckets[k]
        bucket = self._buckets[client_key]
        elapsed = max(0.0, now - bucket.last_refill)
        bucket.tokens = min(self.capacity, bucket.tokens + elapsed * self.refill_per_sec)
        bucket.last_refill = now
        if bucket.tokens >= 1.0:
            bucket.tokens -= 1.0
            return True
        return False


class RequestContextMiddleware(BaseHTTPMiddleware):
    """Attaches X-Request-ID, X-Process-Time-Ms, structured access logs, body cap & rate limit."""

    def __init__(
        self,
        app,  # type: ignore[no-untyped-def]
        rate_limit_rpm: int,
        trust_proxy: bool = False,
        max_request_body_bytes: int = 131_072,
    ) -> None:
        super().__init__(app)
        self.limiter = TokenBucketRateLimiter(rate_limit_rpm)
        self.trust_proxy = trust_proxy
        self.max_request_body_bytes = max_request_body_bytes

    def _client_key(self, request: Request) -> str:
        if self.trust_proxy:
            xff = request.headers.get("x-forwarded-for", "").strip()
            if xff:
                last_hop = xff.split(",")[-1].strip()
                if last_hop:
                    return last_hop
            x_real = request.headers.get("x-real-ip", "").strip()
            if x_real:
                return x_real
        return request.client.host if request.client else "unknown"

    async def dispatch(
        self,
        request: Request,
        call_next: Callable[[Request], Awaitable[Response]],
    ) -> Response:
        raw_req_id = (request.headers.get("X-Request-ID") or "").strip()
        req_id = raw_req_id if _REQUEST_ID_RE.match(raw_req_id) else uuid.uuid4().hex
        token = request_id_ctx.set(req_id)
        start = time.perf_counter()

        try:
            # Pre-parse Content-Length cap + chunked body guard to prevent oversized allocations.
            raw_len = request.headers.get("content-length")
            if raw_len and raw_len.isdigit() and int(raw_len) > self.max_request_body_bytes:
                return JSONResponse(
                    status_code=413,
                    media_type="application/problem+json",
                    headers={"X-Request-ID": req_id},
                    content={
                        "type": "urn:lektor:error:payload-too-large",
                        "title": "Payload Too Large",
                        "status": 413,
                        "detail": (
                            f"Request body exceeds maximum allowed size of "
                            f"{self.max_request_body_bytes} bytes."
                        ),
                        "request_id": req_id,
                    },
                )
            if request.method in {"POST", "PUT", "PATCH"} and (
                not raw_len or not raw_len.isdigit()
            ):
                total = 0
                chunks: list[bytes] = []
                try:
                    async for chunk in request.stream():
                        total += len(chunk)
                        if total > self.max_request_body_bytes:
                            return JSONResponse(
                                status_code=413,
                                media_type="application/problem+json",
                                headers={"X-Request-ID": req_id},
                                content={
                                    "type": "urn:lektor:error:payload-too-large",
                                    "title": "Payload Too Large",
                                    "status": 413,
                                    "detail": (
                                        f"Request body exceeds maximum allowed size of "
                                        f"{self.max_request_body_bytes} bytes."
                                    ),
                                    "request_id": req_id,
                                },
                            )
                        chunks.append(chunk)
                except ClientDisconnect:
                    return Response(status_code=499, headers={"X-Request-ID": req_id})
                request._body = b"".join(chunks)

            # Rate-limit authenticated AI & MCP endpoints (skip CORS OPTIONS, health probes & /app)
            if request.method != "OPTIONS" and (
                request.url.path.startswith("/v1/") or request.url.path == "/mcp"
            ):
                client_ip = self._client_key(request)
                if not self.limiter.allow(client_ip):
                    return JSONResponse(
                        status_code=429,
                        media_type="application/problem+json",
                        headers={"X-Request-ID": req_id},
                        content={
                            "type": "urn:lektor:error:rate-limited",
                            "title": "Rate Limit Exceeded",
                            "status": 429,
                            "detail": "Too many requests. Please slow down.",
                            "request_id": req_id,
                        },
                    )

            response = await call_next(request)
            elapsed_ms = int((time.perf_counter() - start) * 1000)
            response.headers["X-Request-ID"] = req_id
            response.headers["X-Process-Time-Ms"] = str(elapsed_ms)

            logger.info(
                "http_request",
                extra={
                    "extra_fields": {
                        "method": request.method,
                        "path": request.url.path,
                        "status_code": response.status_code,
                        "latency_ms": elapsed_ms,
                    }
                },
            )
            return response
        finally:
            request_id_ctx.reset(token)

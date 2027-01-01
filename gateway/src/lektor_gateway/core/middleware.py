import logging
import re
import time
import uuid
from collections import defaultdict
from dataclasses import dataclass

from starlette.datastructures import Headers, MutableHeaders
from starlette.responses import JSONResponse, Response
from starlette.types import ASGIApp, Message, Receive, Scope, Send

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


class RequestContextMiddleware:
    """Pure ASGI middleware for request IDs, timing, access logs, body cap & rate limit.

    Avoids BaseHTTPMiddleware per-chunk task/memory-stream overhead on SSE streams.
    """

    def __init__(
        self,
        app: ASGIApp,
        rate_limit_rpm: int,
        trust_proxy: bool = False,
        max_request_body_bytes: int = 131_072,
    ) -> None:
        self.app = app
        self.limiter = TokenBucketRateLimiter(rate_limit_rpm)
        self.trust_proxy = trust_proxy
        self.max_request_body_bytes = max_request_body_bytes

    def _client_key(self, headers: Headers, scope: Scope) -> str:
        if self.trust_proxy:
            xff = headers.get("x-forwarded-for", "").strip()
            if xff:
                last_hop = xff.split(",")[-1].strip()
                if last_hop:
                    return last_hop
            x_real = headers.get("x-real-ip", "").strip()
            if x_real:
                return x_real
        client = scope.get("client")
        return client[0] if client else "unknown"

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return

        headers = Headers(scope=scope)
        raw_req_id = (headers.get("x-request-id") or "").strip()
        req_id = raw_req_id if _REQUEST_ID_RE.match(raw_req_id) else uuid.uuid4().hex
        token = request_id_ctx.set(req_id)
        start = time.perf_counter()
        method = str(scope.get("method") or "GET").upper()
        path = str(scope.get("path") or "/")

        try:
            # Pre-parse Content-Length cap + chunked body guard to prevent oversized allocations.
            raw_len = headers.get("content-length")
            if raw_len and raw_len.isdigit() and int(raw_len) > self.max_request_body_bytes:
                resp = JSONResponse(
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
                await resp(scope, receive, send)
                return

            app_receive = receive
            if method in {"POST", "PUT", "PATCH"} and (not raw_len or not raw_len.isdigit()):
                total = 0
                chunks: list[bytes] = []
                disconnected = False
                while True:
                    msg = await receive()
                    msg_type = msg.get("type")
                    if msg_type == "http.disconnect":
                        disconnected = True
                        break
                    if msg_type == "http.request":
                        body = msg.get("body", b"")
                        if body:
                            total += len(body)
                            if total > self.max_request_body_bytes:
                                resp = JSONResponse(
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
                                await resp(scope, receive, send)
                                return
                            chunks.append(body)
                        if not msg.get("more_body", False):
                            break
                if disconnected:
                    resp = Response(status_code=499, headers={"X-Request-ID": req_id})
                    await resp(scope, receive, send)
                    return

                buffered_body = b"".join(chunks)
                body_sent = False

                async def _replay_receive() -> Message:
                    nonlocal body_sent
                    if not body_sent:
                        body_sent = True
                        return {
                            "type": "http.request",
                            "body": buffered_body,
                            "more_body": False,
                        }
                    return await receive()

                app_receive = _replay_receive

            # Rate-limit authenticated AI & MCP endpoints (skip CORS OPTIONS, health probes & /app)
            if method != "OPTIONS" and (path.startswith("/v1/") or path == "/mcp"):
                client_ip = self._client_key(headers, scope)
                if not self.limiter.allow(client_ip):
                    resp = JSONResponse(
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
                    await resp(scope, app_receive, send)
                    return

            status_code = 500

            async def _send_wrapper(message: Message) -> None:
                nonlocal status_code
                if message["type"] == "http.response.start":
                    status_code = int(message["status"])
                    elapsed_ms = int((time.perf_counter() - start) * 1000)
                    mutable_headers = MutableHeaders(scope=message)
                    mutable_headers["X-Request-ID"] = req_id
                    mutable_headers["X-Process-Time-Ms"] = str(elapsed_ms)
                await send(message)

            await self.app(scope, app_receive, _send_wrapper)

            elapsed_ms = int((time.perf_counter() - start) * 1000)
            logger.info(
                "http_request",
                extra={
                    "extra_fields": {
                        "method": method,
                        "path": path,
                        "status_code": status_code,
                        "latency_ms": elapsed_ms,
                    }
                },
            )
        finally:
            request_id_ctx.reset(token)

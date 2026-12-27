import hashlib
from pathlib import Path

from fastapi import APIRouter, Request
from fastapi.responses import HTMLResponse, JSONResponse, Response

router = APIRouter(tags=["web"])

_WEB_DIR = Path(__file__).resolve().parent.parent / "web"
_APP_HTML = (_WEB_DIR / "app.html").read_text(encoding="utf-8")
_APP_JS = (_WEB_DIR / "app.js").read_text(encoding="utf-8")
_ICON_SVG = (_WEB_DIR / "icon.svg").read_text(encoding="utf-8")
_APPLE_ICON_PNG = (_WEB_DIR / "apple-touch-icon.png").read_bytes()

_APP_HTML_ETAG = f'"{hashlib.sha256(_APP_HTML.encode("utf-8")).hexdigest()[:16]}"'
_APP_JS_ETAG = f'"{hashlib.sha256(_APP_JS.encode("utf-8")).hexdigest()[:16]}"'


_APP_SECURITY_HEADERS = {
    "Cache-Control": "no-cache, must-revalidate",
    "X-Content-Type-Options": "nosniff",
    "X-Frame-Options": "DENY",
    "Referrer-Policy": "no-referrer",
    "Content-Security-Policy": (
        "default-src 'self'; "
        "script-src 'self'; "
        "style-src 'self' 'unsafe-inline'; "
        "img-src 'self' data:; "
        "connect-src 'self'; "
        "object-src 'none'; "
        "frame-ancestors 'none'; "
        "base-uri 'self'"
    ),
}


def _etag_matches(header_value: str | None, expected: str) -> bool:
    if not header_value:
        return False
    norm_expected = expected.strip().removeprefix("W/").strip()
    for raw in header_value.split(","):
        etag = raw.strip()
        if etag == "*":
            return True
        if etag.removeprefix("W/").strip() == norm_expected:
            return True
    return False


@router.get("/app", response_class=HTMLResponse)
async def mobile_pwa(request: Request) -> Response:
    """Zero-dependency Mobile & Cross-Platform Web App (PWA) for iOS, Android, Linux & Windows."""
    headers = {**_APP_SECURITY_HEADERS, "ETag": _APP_HTML_ETAG}
    if _etag_matches(request.headers.get("if-none-match"), _APP_HTML_ETAG):
        return Response(status_code=304, headers=headers)
    return HTMLResponse(
        content=_APP_HTML,
        headers=headers,
    )


@router.get("/app/manifest.webmanifest")
async def pwa_manifest() -> JSONResponse:
    return JSONResponse(
        content={
            "name": "Lektor — Private Writing Assistant",
            "short_name": "Lektor",
            "description": "Self-hosted multilingual grammar, rewrite, and translation studio.",
            "start_url": "/app",
            "display": "standalone",
            "background_color": "#0f1115",
            "theme_color": "#14161a",
            "icons": [
                {
                    "src": "/app/icon.svg",
                    "sizes": "any",
                    "type": "image/svg+xml",
                    "purpose": "any maskable",
                }
            ],
        },
        media_type="application/manifest+json",
        headers={"Cache-Control": "public, max-age=86400"},
    )


@router.get("/app/app.js")
async def pwa_script(request: Request) -> Response:
    headers = {
        "Cache-Control": "no-cache, must-revalidate",
        "X-Content-Type-Options": "nosniff",
        "ETag": _APP_JS_ETAG,
    }
    if _etag_matches(request.headers.get("if-none-match"), _APP_JS_ETAG):
        return Response(status_code=304, headers=headers)
    return Response(
        content=_APP_JS,
        media_type="application/javascript; charset=utf-8",
        headers=headers,
    )


@router.get("/app/icon.svg")
async def pwa_icon() -> Response:
    return Response(
        content=_ICON_SVG,
        media_type="image/svg+xml",
        headers={"Cache-Control": "public, max-age=86400"},
    )


@router.get("/app/apple-touch-icon.png")
async def pwa_apple_touch_icon() -> Response:
    return Response(
        content=_APPLE_ICON_PNG,
        media_type="image/png",
        headers={"Cache-Control": "public, max-age=86400"},
    )

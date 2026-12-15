from pathlib import Path

from fastapi import APIRouter
from fastapi.responses import HTMLResponse, JSONResponse, Response

router = APIRouter(tags=["web"])

_WEB_DIR = Path(__file__).resolve().parent.parent / "web"
_APP_HTML = (_WEB_DIR / "app.html").read_text(encoding="utf-8")
_ICON_SVG = (_WEB_DIR / "icon.svg").read_text(encoding="utf-8")


_APP_SECURITY_HEADERS = {
    "Cache-Control": "no-cache, must-revalidate",
    "X-Content-Type-Options": "nosniff",
    "X-Frame-Options": "DENY",
    "Referrer-Policy": "no-referrer",
    "Content-Security-Policy": (
        "default-src 'self'; "
        "script-src 'self' 'unsafe-inline'; "
        "style-src 'self' 'unsafe-inline'; "
        "img-src 'self' data:; "
        "connect-src 'self'; "
        "frame-ancestors 'none'; "
        "base-uri 'self'"
    ),
}


@router.get("/app", response_class=HTMLResponse)
async def mobile_pwa() -> HTMLResponse:
    """Zero-dependency Mobile & Cross-Platform Web App (PWA) for iOS, Android, Linux & Windows."""
    return HTMLResponse(
        content=_APP_HTML,
        headers=_APP_SECURITY_HEADERS,
    )


@router.get("/app/manifest.webmanifest")
async def pwa_manifest() -> JSONResponse:
    return JSONResponse(
        content={
            "name": "Lektor — Private Writing Assistant",
            "short_name": "Lektor",
            "description": "Self-hosted English & German grammar, rewrite, and translation studio.",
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
    )


@router.get("/app/icon.svg")
async def pwa_icon() -> Response:
    return Response(content=_ICON_SVG, media_type="image/svg+xml")

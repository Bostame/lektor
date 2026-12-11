from pathlib import Path

from fastapi import APIRouter
from fastapi.responses import HTMLResponse, JSONResponse, Response

router = APIRouter(tags=["web"])

_WEB_DIR = Path(__file__).resolve().parent.parent / "web"
_APP_HTML = (_WEB_DIR / "app.html").read_text(encoding="utf-8")

_ICON_SVG = """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128">
  <defs>
    <linearGradient id="g" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0%" stop-color="#1d4ed8"/>
      <stop offset="100%" stop-color="#0ea5e9"/>
    </linearGradient>
  </defs>
  <rect width="128" height="128" rx="28" fill="url(#g)"/>
  <circle cx="64" cy="64" r="34" fill="none" stroke="#ffffff" stroke-width="8" opacity="0.92"/>
  <path d="M51 66l9 9 19-22" fill="none" stroke="#ffffff"
        stroke-width="8" stroke-linecap="round" stroke-linejoin="round"/>
</svg>"""


@router.get("/app", response_class=HTMLResponse)
async def mobile_pwa() -> HTMLResponse:
    """Zero-dependency Mobile & Cross-Platform Web App (PWA) for iOS, Android, Linux & Windows."""
    return HTMLResponse(content=_APP_HTML)


@router.get("/app/manifest.webmanifest")
async def pwa_manifest() -> JSONResponse:
    return JSONResponse(
        content={
            "name": "Lektor — Private Writing Assistant",
            "short_name": "Lektor",
            "description": "Self-hosted English & German grammar, rewrite, and translation studio.",
            "start_url": "/app",
            "display": "standalone",
            "background_color": "#0f0f13",
            "theme_color": "#0a84ff",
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

from fastapi.testclient import TestClient

from lektor_gateway.config import Settings
from lektor_gateway.main import create_app


def test_mobile_pwa_routes_served() -> None:
    app = create_app(settings=Settings(api_key=None, enable_harper=False))
    with TestClient(app) as client:
        root = client.get("/")
        assert root.status_code == 200
        endpoints = root.json()["endpoints"]
        assert endpoints["app"] == "/app"
        assert endpoints["check"] == "/v1/check"

        html = client.get("/app")
        assert html.status_code == 200
        assert "text/html" in html.headers["content-type"]
        assert 'data-pillar="fix"' in html.text
        assert 'data-pillar="rewrite"' in html.text
        assert 'data-pillar="translate"' in html.text
        assert 'id="mainView"' in html.text
        assert 'id="disconnectBtn"' in html.text
        assert 'id="connStatusPill"' in html.text

        manifest = client.get("/app/manifest.webmanifest")
        assert manifest.status_code == 200
        assert manifest.json()["start_url"] == "/app"

        icon = client.get("/app/icon.svg")
        assert icon.status_code == 200
        assert "<svg" in icon.text
        assert "Fountain Pen Nib" in icon.text

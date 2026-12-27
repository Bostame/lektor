#!/usr/bin/env python3
"""Publish Lektor browser extension zips to Chrome Web Store, Firefox AMO, and Edge Add-ons.

Uses Python 3 standard library only (zero third-party dependencies handling store credentials).
Each store is independently opt-in: if its required environment variables are unset, that store
is skipped cleanly without failing the release workflow.
"""

from __future__ import annotations

import argparse
import base64
import hashlib
import hmac
import json
import os
import secrets
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import zipfile
from pathlib import Path
from typing import Any

USER_AGENT = "Lektor-Release-Publisher/1.0 (+https://github.com/Bostame/lektor)"
DEFAULT_TIMEOUT = 60
POLL_INTERVAL_SECONDS = 5
MAX_POLL_ATTEMPTS = 36  # 3 minutes


def _env(name: str) -> str:
    return os.environ.get(name, "").strip()


class _NoRedirectHandler(urllib.request.HTTPRedirectHandler):
    """Fail closed on HTTP 3xx redirects so store API credentials are never forwarded."""

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise urllib.error.HTTPError(
            req.full_url,
            code,
            f"Unexpected redirect ({code}) refused for security",
            headers,
            fp,
        )


_HTTP_OPENER = urllib.request.build_opener(_NoRedirectHandler())


def _http_json(
    method: str,
    url: str,
    *,
    headers: dict[str, str] | None = None,
    data: bytes | None = None,
    timeout: int = DEFAULT_TIMEOUT,
) -> tuple[int, dict[str, str], Any]:
    req_headers = {"User-Agent": USER_AGENT}
    if headers:
        req_headers.update(headers)
    req = urllib.request.Request(url, data=data, headers=req_headers, method=method)
    try:
        with _HTTP_OPENER.open(req, timeout=timeout) as resp:
            raw = resp.read()
            resp_headers = {k.lower(): v for k, v in resp.headers.items()}
            text = raw.decode("utf-8", errors="replace").strip()
            if text:
                try:
                    payload = json.loads(text)
                except json.JSONDecodeError:
                    payload = {}
            else:
                payload = {}
            return resp.status, resp_headers, payload
    except urllib.error.HTTPError as exc:
        body = exc.read().decode("utf-8", errors="replace")[:500]
        raise RuntimeError(f"HTTP {exc.code} from {urllib.parse.urlsplit(url).netloc}: {body}") from None
    except urllib.error.URLError as exc:
        raise RuntimeError(f"Network error contacting {urllib.parse.urlsplit(url).netloc}: {exc.reason}") from None


def _b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def _amo_jwt(issuer: str, secret: str) -> str:
    now = int(time.time())
    header = {"alg": "HS256", "typ": "JWT"}
    payload = {
        "iss": issuer,
        "jti": secrets.token_hex(16),
        "iat": now,
        "exp": now + 300,
    }
    signing_input = (
        f"{_b64url(json.dumps(header, separators=(',', ':')).encode('utf-8'))}."
        f"{_b64url(json.dumps(payload, separators=(',', ':')).encode('utf-8'))}"
    )
    sig = hmac.new(secret.encode("utf-8"), signing_input.encode("ascii"), hashlib.sha256).digest()
    return f"{signing_input}.{_b64url(sig)}"


def _build_multipart(fields: dict[str, str], file_field: str, filename: str, file_bytes: bytes) -> tuple[str, bytes]:
    boundary = f"----LektorBoundary{secrets.token_hex(12)}"
    safe_filename = filename.replace("\r", "").replace("\n", "").replace('"', "_")
    parts: list[bytes] = []
    for key, value in fields.items():
        parts.append(
            f"--{boundary}\r\n"
            f'Content-Disposition: form-data; name="{key}"\r\n\r\n'
            f"{value}\r\n".encode()
        )
    parts.append(
        f"--{boundary}\r\n"
        f'Content-Disposition: form-data; name="{file_field}"; filename="{safe_filename}"\r\n'
        f"Content-Type: application/zip\r\n\r\n".encode()
        + file_bytes
        + b"\r\n"
    )
    parts.append(f"--{boundary}--\r\n".encode())
    return f"multipart/form-data; boundary={boundary}", b"".join(parts)


def publish_chrome(zip_path: Path) -> str:
    publisher_id = _env("CHROME_PUBLISHER_ID")
    item_id = _env("CHROME_EXTENSION_ID")
    client_id = _env("CHROME_CLIENT_ID")
    client_secret = _env("CHROME_CLIENT_SECRET")
    refresh_token = _env("CHROME_REFRESH_TOKEN")
    if not all([publisher_id, item_id, client_id, client_secret, refresh_token]):
        return "skipped (Chrome Web Store secrets not configured)"

    # 1. Exchange OAuth2 refresh token for short-lived access token
    token_body = urllib.parse.urlencode(
        {
            "client_id": client_id,
            "client_secret": client_secret,
            "refresh_token": refresh_token,
            "grant_type": "refresh_token",
        }
    ).encode("utf-8")
    _, _, token_resp = _http_json(
        "POST",
        "https://oauth2.googleapis.com/token",
        headers={"Content-Type": "application/x-www-form-urlencoded"},
        data=token_body,
    )
    access_token = token_resp.get("access_token")
    if not access_token:
        raise RuntimeError("Chrome Web Store OAuth token exchange did not return access_token")

    auth = {"Authorization": f"Bearer {access_token}"}
    pub_enc = urllib.parse.quote(publisher_id, safe="")
    item_enc = urllib.parse.quote(item_id, safe="")

    # 2. Upload package via Chrome Web Store API v2
    upload_url = f"https://chromewebstore.googleapis.com/upload/v2/publishers/{pub_enc}/items/{item_enc}:upload"
    _, _, upload_resp = _http_json(
        "POST",
        upload_url,
        headers={**auth, "Content-Type": "application/zip"},
        data=zip_path.read_bytes(),
        timeout=120,
    )
    upload_state = upload_resp.get("uploadState", "")

    # 3. Poll :fetchStatus if upload is still processing
    if upload_state == "IN_PROGRESS":
        status_url = f"https://chromewebstore.googleapis.com/v2/publishers/{pub_enc}/items/{item_enc}:fetchStatus"
        for _ in range(MAX_POLL_ATTEMPTS):
            time.sleep(POLL_INTERVAL_SECONDS)
            _, _, status_resp = _http_json("GET", status_url, headers=auth)
            upload_state = status_resp.get("lastAsyncUploadState", "")
            if upload_state != "IN_PROGRESS":
                break
    if upload_state != "SUCCEEDED":
        raise RuntimeError(f"Chrome Web Store upload ended with state: {upload_state or 'UNKNOWN'}")

    # 4. Submit item for review/publish
    publish_url = f"https://chromewebstore.googleapis.com/v2/publishers/{pub_enc}/items/{item_enc}:publish"
    _, _, pub_resp = _http_json(
        "POST",
        publish_url,
        headers={**auth, "Content-Type": "application/json"},
        data=b"{}",
    )
    state = pub_resp.get("state", "SUBMITTED")
    return f"published (state={state})"


def publish_firefox(zip_path: Path) -> str:
    addon_id = _env("FIREFOX_ADDON_ID")
    issuer = _env("FIREFOX_JWT_ISSUER")
    secret = _env("FIREFOX_JWT_SECRET")
    if not all([addon_id, issuer, secret]):
        return "skipped (Firefox AMO secrets not configured)"

    def amo_headers(extra: dict[str, str] | None = None) -> dict[str, str]:
        hdrs = {"Authorization": f"JWT {_amo_jwt(issuer, secret)}"}
        if extra:
            hdrs.update(extra)
        return hdrs

    # 1. Upload zip to AMO v5
    ctype, body = _build_multipart({"channel": "listed"}, "upload", zip_path.name, zip_path.read_bytes())
    _, _, upload_resp = _http_json(
        "POST",
        "https://addons.mozilla.org/api/v5/addons/upload/",
        headers=amo_headers({"Content-Type": ctype}),
        data=body,
        timeout=120,
    )
    uuid = upload_resp.get("uuid")
    if not uuid:
        raise RuntimeError("Firefox AMO upload did not return an upload UUID")

    # 2. Poll validation until processed
    uuid_enc = urllib.parse.quote(str(uuid), safe="")
    poll_url = f"https://addons.mozilla.org/api/v5/addons/upload/{uuid_enc}/"
    valid = False
    processed = False
    for _ in range(MAX_POLL_ATTEMPTS):
        _, _, status_resp = _http_json("GET", poll_url, headers=amo_headers())
        processed = bool(status_resp.get("processed"))
        valid = bool(status_resp.get("valid"))
        if processed:
            break
        time.sleep(POLL_INTERVAL_SECONDS)

    if not processed:
        raise RuntimeError("Firefox AMO validation timed out")
    if not valid:
        raise RuntimeError("Firefox AMO validation failed; check AMO Developer Hub for details")

    # 3. Create new listed version referencing validated upload
    addon_enc = urllib.parse.quote(addon_id, safe="")
    version_url = f"https://addons.mozilla.org/api/v5/addons/addon/{addon_enc}/versions/"
    _, _, ver_resp = _http_json(
        "POST",
        version_url,
        headers=amo_headers({"Content-Type": "application/json"}),
        data=json.dumps({"upload": uuid}).encode("utf-8"),
    )
    ver_num = ver_resp.get("version", "created")
    return f"published (version={ver_num})"


def publish_edge(zip_path: Path, version: str) -> str:
    product_id = _env("EDGE_PRODUCT_ID")
    client_id = _env("EDGE_CLIENT_ID")
    api_key = _env("EDGE_API_KEY")
    if not all([product_id, client_id, api_key]):
        return "skipped (Edge Add-ons secrets not configured)"

    base_headers = {
        "Authorization": f"ApiKey {api_key}",
        "X-ClientID": client_id,
    }
    prod_enc = urllib.parse.quote(product_id, safe="")
    base_url = f"https://api.addons.microsoftedge.microsoft.com/v1/products/{prod_enc}"

    # 1. Upload draft package (returns 202 + Location header containing operation ID)
    _, resp_headers, _ = _http_json(
        "POST",
        f"{base_url}/submissions/draft/package",
        headers={**base_headers, "Content-Type": "application/zip"},
        data=zip_path.read_bytes(),
        timeout=120,
    )
    op_id = resp_headers.get("location", "").strip().split("?", 1)[0].rstrip("/").split("/")[-1]
    if not op_id:
        raise RuntimeError("Edge Add-ons upload did not return an operation ID in Location header")

    # 2. Poll draft package validation status
    op_enc = urllib.parse.quote(op_id, safe="")
    poll_url = f"{base_url}/submissions/draft/package/operations/{op_enc}"
    status = "InProgress"
    for _ in range(MAX_POLL_ATTEMPTS):
        time.sleep(POLL_INTERVAL_SECONDS)
        _, _, op_resp = _http_json("GET", poll_url, headers=base_headers)
        status = str(op_resp.get("status", ""))
        if status != "InProgress":
            break
    if status != "Succeeded":
        raise RuntimeError(f"Edge Add-ons package validation ended with status: {status}")

    # 3. Publish submission
    notes = json.dumps({"notes": f"Automated release v{version} from GitHub Actions."}).encode("utf-8")
    _http_json(
        "POST",
        f"{base_url}/submissions",
        headers={**base_headers, "Content-Type": "application/json"},
        data=notes,
    )
    return "published (submitted for certification)"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Publish Lektor browser extension packages to configured stores.")
    parser.add_argument("--chromium-zip", required=True, type=Path, help="Path to Chromium/Edge .zip package")
    parser.add_argument("--firefox-zip", required=True, type=Path, help="Path to Firefox .zip package")
    parser.add_argument("--version", required=True, help="Release version string (e.g. 0.8.0)")
    args = parser.parse_args(argv)

    if not args.chromium_zip.is_file():
        print(f"[error] Chromium zip not found: {args.chromium_zip}", file=sys.stderr)
        return 1
    if not args.firefox_zip.is_file():
        print(f"[error] Firefox zip not found: {args.firefox_zip}", file=sys.stderr)
        return 1

    for label, zpath in [("Chromium", args.chromium_zip), ("Firefox", args.firefox_zip)]:
        with zipfile.ZipFile(zpath, "r") as zf:
            manifest = json.loads(zf.read("manifest.json").decode("utf-8"))
        manifest_ver = str(manifest.get("version", "")).strip()
        if manifest_ver != args.version:
            print(
                f"[error] {label} manifest.json version ({manifest_ver}) does not match release version ({args.version})",
                file=sys.stderr,
            )
            return 1

    results: list[tuple[str, str]] = []
    failures: list[str] = []

    for label, fn in [
        ("Chrome Web Store", lambda: publish_chrome(args.chromium_zip)),
        ("Firefox Add-ons", lambda: publish_firefox(args.firefox_zip)),
        ("Microsoft Edge Add-ons", lambda: publish_edge(args.chromium_zip, args.version)),
    ]:
        try:
            outcome = fn()
            results.append((label, outcome))
            print(f"[store] {label}: {outcome}")
        except Exception as exc:  # noqa: BLE001
            failures.append(f"{label}: {exc}")
            print(f"[error] {label}: {exc}", file=sys.stderr)

    if failures:
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

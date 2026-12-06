"""Minimal App Store Connect API client. Never prints the token or key material."""

from __future__ import annotations

from pathlib import Path
import json
import re
import subprocess
from urllib.error import HTTPError
from urllib.parse import urlencode
from urllib.request import Request, urlopen

BUNDLE_ID = "com.younhj.nearbychess"
BASE = "https://api.appstoreconnect.apple.com"


def _token() -> str:
    key_dir = Path.home() / "Private/testflight-smoke"
    key_paths = list(key_dir.glob("AuthKey_*.p8"))
    issuer_file = key_dir / "issuer-id.txt"
    if len(key_paths) != 1 or not issuer_file.is_file():
        raise SystemExit("AUTH_FILES_MISSING")
    key_path = key_paths[0]
    key_id = key_path.stem.removeprefix("AuthKey_")
    issuer_id = issuer_file.read_text(encoding="ascii").strip()
    if not re.fullmatch(r"[A-Z0-9]{10}", key_id) or not re.fullmatch(r"[a-f0-9-]{36}", issuer_id):
        raise SystemExit("AUTH_METADATA_INVALID")
    result = subprocess.run(
        ["xcrun", "altool", "--generate-jwt", "--apiKey", key_id,
         "--apiIssuer", issuer_id, "--p8-file-path", str(key_path)],
        capture_output=True, text=True, check=False,
    )
    # Recent altool versions write the token to stderr.
    match = re.search(r"eyJ[A-Za-z0-9_-]+\.eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+", result.stdout + result.stderr)
    if result.returncode or not match:
        raise SystemExit("JWT_GENERATION_FAILED")
    return match.group(0)


_TOKEN = _token()


def request(method: str, path: str, query: dict[str, str] | None = None, body: dict | None = None) -> dict:
    url = BASE + path + ("?" + urlencode(query) if query else "")
    data = json.dumps(body).encode() if body is not None else None
    req = Request(url, data=data, method=method, headers={
        "Authorization": f"Bearer {_TOKEN}",
        "Accept": "application/json",
        "Content-Type": "application/json",
    })
    try:
        with urlopen(req, timeout=30) as response:
            raw = response.read()
            return json.loads(raw) if raw else {}
    except HTTPError as error:
        try:
            errors = json.load(error).get("errors", [])
            reason = "; ".join(f"{e.get('title')}: {e.get('detail')}" for e in errors)
        except Exception:
            reason = ""
        raise SystemExit(f"APP_STORE_CONNECT_HTTP_{error.code} {method} {path} {reason}") from None


def get(path: str, query: dict[str, str] | None = None) -> dict:
    return request("GET", path, query)


def app_id() -> str:
    apps = get("/v1/apps", {"filter[bundleId]": BUNDLE_ID, "limit": "1"}).get("data", [])
    if not apps:
        raise SystemExit("APP_RECORD_NOT_FOUND")
    return apps[0]["id"]


def mask(email: str) -> str:
    name, _, domain = email.partition("@")
    return f"{name[:2]}***@{domain}"

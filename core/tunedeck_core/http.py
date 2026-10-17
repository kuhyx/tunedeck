"""Default transport (requests + certifi CA bundle); hosts/tests may inject their own."""

from __future__ import annotations

import contextlib
from collections.abc import Callable, Mapping
from pathlib import Path
from typing import Any

import certifi
import requests

from tunedeck_core.errors import NetworkError

TIMEOUT_S = 30
API_TIMEOUT_S = 10  # InnerTube answers in well under a second or not at all
CHUNK = 64 * 1024
USER_AGENT = "tunedeck/0.1 (+https://github.com/kuhyx/tunedeck)"

_SESSION = requests.Session()
_SESSION.headers["User-Agent"] = USER_AGENT
# Explicit bundle: Chaquopy has no system CA store that urllib would find.
_SESSION.verify = certifi.where()


def http_get(url: str, params: Mapping[str, str] | None = None) -> bytes:
    """GET `url` and return the body; any failure is NetworkError."""
    try:
        resp = _SESSION.get(url, params=params, timeout=TIMEOUT_S)
        resp.raise_for_status()
    except requests.RequestException as exc:
        answer = exc.response
        raise NetworkError(str(exc), answer.status_code if answer is not None else None) from exc
    return resp.content


def http_post_json(
    url: str, body: Mapping[str, Any], headers: Mapping[str, str]
) -> Mapping[str, Any]:
    """POST `body` as JSON and return the parsed JSON answer; any failure is NetworkError."""
    try:
        resp = _SESSION.post(url, json=body, headers=dict(headers), timeout=API_TIMEOUT_S)
        resp.raise_for_status()
        parsed: Mapping[str, Any] = resp.json()
    except (requests.RequestException, ValueError) as exc:  # JSONDecodeError is both
        answer = getattr(exc, "response", None)
        raise NetworkError(str(exc), answer.status_code if answer is not None else None) from exc
    return parsed


def http_download(url: str, dest: Path, progress: Callable[[float], None]) -> None:
    """Stream `url` to `dest` via a .part file, reporting 0..1 progress."""
    part = dest.with_name(dest.name + ".part")
    try:
        resp = _SESSION.get(url, stream=True, timeout=TIMEOUT_S)
        resp.raise_for_status()
        total = int(resp.headers.get("Content-Length") or 0)
        done = 0
        with part.open("wb") as fh:
            for chunk in resp.iter_content(CHUNK):
                fh.write(chunk)
                done += len(chunk)
                if total:
                    progress(min(done / total, 0.999))
    except requests.RequestException as exc:
        with contextlib.suppress(FileNotFoundError):
            part.unlink()
        raise NetworkError(str(exc)) from exc
    part.replace(dest)
    progress(1.0)

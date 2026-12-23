"""Default requests-based transport (session faked) and opt-in live checks."""

from __future__ import annotations

import io
from pathlib import Path
from typing import Any

import pytest
import requests

from tunedeck_core import http, rss
from tunedeck_core.errors import NetworkError


class _Session:
    def __init__(self, body: bytes, status: int = 200, length: bool = True) -> None:
        self.body, self.status, self.length = body, status, length
        self.calls: list[tuple[str, dict[str, Any]]] = []

    def post(self, url: str, **kwargs: Any) -> requests.Response:
        resp = self.get(url, **kwargs)
        resp._content = self.body
        return resp

    def get(self, url: str, **kwargs: Any) -> requests.Response:
        self.calls.append((url, kwargs))
        resp = requests.Response()
        resp.status_code = self.status
        resp.url = url
        resp.raw = io.BytesIO(self.body)
        if self.length:
            resp.headers["Content-Length"] = str(len(self.body))
        return resp


def test_http_get_ok_and_error(monkeypatch: pytest.MonkeyPatch) -> None:
    session = _Session(b"hello")
    monkeypatch.setattr(http, "_SESSION", session)
    assert http.http_get("https://x", {"a": "1"}) == b"hello"
    assert session.calls[0][1]["params"] == {"a": "1"}
    monkeypatch.setattr(http, "_SESSION", _Session(b"", status=503))
    with pytest.raises(NetworkError, match="503"):
        http.http_get("https://x")


def test_http_post_json_ok_and_failures(monkeypatch: pytest.MonkeyPatch) -> None:
    session = _Session(b'{"a": 1}')
    monkeypatch.setattr(http, "_API", session)
    assert http.http_post_json("https://x", {"q": 1}, {"H": "v"}) == {"a": 1}
    assert session.calls[0][1]["json"] == {"q": 1}
    assert session.calls[0][1]["headers"] == {"H": "v"}
    monkeypatch.setattr(http, "_API", _Session(b"", status=429))
    with pytest.raises(NetworkError, match="429") as err:
        http.http_post_json("https://x", {}, {})
    assert err.value.status == 429
    monkeypatch.setattr(http, "_API", _Session(b"<html>"))
    with pytest.raises(NetworkError):
        http.http_post_json("https://x", {}, {})


def test_http_status_is_a_two_byte_get_and_never_raises(monkeypatch: pytest.MonkeyPatch) -> None:
    session = _Session(b"", status=403)
    monkeypatch.setattr(http, "_SESSION", session)
    assert http.http_status("https://x", {"User-Agent": "UA"}) == 403
    assert session.calls[0][1]["headers"] == {"User-Agent": "UA", "Range": "bytes=0-1"}

    def offline(*_args: Any, **_kwargs: Any) -> requests.Response:
        raise requests.ConnectionError

    monkeypatch.setattr(session, "get", offline)
    assert http.http_status("https://x", {}) is None


def test_http_download_progress_and_atomic(monkeypatch: pytest.MonkeyPatch, tmp_path: Path) -> None:
    body = b"x" * (3 * http.CHUNK + 1)
    monkeypatch.setattr(http, "_SESSION", _Session(body))
    seen: list[float] = []
    dest = tmp_path / "a.mp3"
    http.http_download("https://x", dest, seen.append)
    assert dest.read_bytes() == body
    assert seen[-1] == 1.0
    assert seen == sorted(seen)
    assert not list(tmp_path.glob("*.part"))
    seen.clear()
    monkeypatch.setattr(http, "_SESSION", _Session(b"abc", length=False))
    http.http_download("https://x", dest, seen.append)
    assert seen == [1.0]


def test_http_download_failure_cleans_up(monkeypatch: pytest.MonkeyPatch, tmp_path: Path) -> None:
    monkeypatch.setattr(http, "_SESSION", _Session(b"", status=404))
    with pytest.raises(NetworkError, match="404"):
        http.http_download("https://x", tmp_path / "a.mp3", lambda _p: None)
    assert list(tmp_path.iterdir()) == []


@pytest.mark.live
def test_live_itunes_search() -> None:
    assert rss.search_podcasts(http.http_get, "linux", limit=3)

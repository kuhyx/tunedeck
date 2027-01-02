"""GET /cover: YouTube's image hosts only, images only, token needed."""

from __future__ import annotations

import io
from contextlib import nullcontext
from email.message import Message
from types import SimpleNamespace
from typing import TYPE_CHECKING, Any
from urllib.parse import quote

import pytest
from conftest import TOKEN, Live
from http_util import request

from tunedeck_desktop import covers
from tunedeck_desktop.server import AppConfig

if TYPE_CHECKING:
    from collections.abc import Callable

COVER = "https://i.ytimg.com/vi/abc/hqdefault.jpg"


def _answers(kind: str, body: bytes) -> Callable[..., Any]:
    headers = Message()
    headers["Content-Type"] = kind
    response = SimpleNamespace(headers=headers, read=io.BytesIO(body).read)
    return lambda _url, timeout: nullcontext(response) if timeout else None


@pytest.mark.parametrize(
    ("url", "allowed"),
    [
        (COVER, True),
        ("https://yt3.ggpht.com/a=s88", True),
        ("https://www.gstatic.com/youtube/media/ytm/images/pbg/a.png", True),
        ("https://csi.gstatic.com/a.png", False),
        ("http://i.ytimg.com/vi/abc/0.jpg", False),
        ("https://www.youtube.com/watch?v=abc", False),
        ("https://evilytimg.com/a.jpg", False),
        ("https://i.ytimg.com@127.0.0.1/a.jpg", False),
        ("https://i.ytimg.com:8080/a.jpg", False),
        ("https://i.ytimg.com:port/a.jpg", False),
        ("", False),
    ],
)
def test_only_the_image_hosts(url: str, allowed: bool) -> None:  # noqa: FBT001
    assert covers.is_cover_url(url) is allowed
    got = covers.fetch_cover(url, _answers("image/jpeg", b"jpg"))
    assert got == (("image/jpeg", b"jpg") if allowed else None)


def test_only_images_of_a_sane_size(monkeypatch: pytest.MonkeyPatch) -> None:
    assert covers.fetch_cover(COVER, _answers("text/html", b"<p>")) is None
    assert covers.fetch_cover(COVER, _answers("image/svg+xml", b"<svg>")) is None
    monkeypatch.setattr(covers, "MAX_BYTES", 2)
    assert covers.fetch_cover(COVER, _answers("image/png", b"123")) is None


def test_no_network_is_no_cover() -> None:
    def refuse(_url: str, timeout: int) -> None:
        raise ConnectionRefusedError(timeout)

    assert covers.fetch_cover(COVER, refuse) is None


def test_the_route_needs_the_token(live: Live) -> None:
    asked: list[str] = []

    def cover(url: str) -> tuple[str, bytes] | None:
        asked.append(url)
        return ("image/jpeg", b"jpg") if url == COVER else None

    old = live.server.config
    live.server.config = AppConfig(
        old.web_root, old.media_root, old.token, old.core_call, cover
    )
    path = f"/cover?url={quote(COVER, safe='')}"
    assert request(live.port, "GET", path).status == 401
    assert asked == []
    reply = request(live.port, "GET", f"{path}&token={TOKEN}")
    assert (reply.status, reply.body) == (200, b"jpg")
    assert reply.headers["content-type"] == "image/jpeg"
    assert request(live.port, "HEAD", f"{path}&token={TOKEN}").body == b""
    assert request(live.port, "GET", f"/cover?url=x&token={TOKEN}").status == 404

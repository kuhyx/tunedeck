"""GET/HEAD /media: auth, Range support, path-traversal refusal."""

from __future__ import annotations

from typing import TYPE_CHECKING
from urllib.parse import quote

from conftest import TOKEN, Live
from http_util import request

if TYPE_CHECKING:
    from pathlib import Path

TRACK = bytes(range(250)) * 4
HDR = {"X-Tunedeck-Token": TOKEN}


def _get(live: Live, rel: str, headers: dict[str, str] | None = None) -> int:
    path = f"/media?path={quote(rel)}"
    return request(live.port, "GET", path, headers={**HDR, **(headers or {})}).status


def test_full_file(live: Live) -> None:
    reply = request(live.port, "GET", "/media?path=album/track.m4a", headers=HDR)
    assert reply.status == 200
    assert reply.body == TRACK
    assert reply.headers["content-type"] == "audio/mp4"
    assert reply.headers["accept-ranges"] == "bytes"
    assert reply.headers["content-length"] == "1000"


def test_token_via_query_for_media_elements(live: Live) -> None:
    path = f"/media?path=album/track.m4a&token={TOKEN}"
    assert request(live.port, "GET", path).status == 200


def test_absolute_path_inside_root_is_allowed(live: Live) -> None:
    assert _get(live, str(live.media_root / "album" / "track.m4a")) == 200


def test_unauthorized_is_401(live: Live) -> None:
    assert request(live.port, "GET", "/media?path=album/track.m4a").status == 401
    path = "/media?path=album/track.m4a&token=wrong"
    assert request(live.port, "GET", path).status == 401


def test_range_start_end(live: Live) -> None:
    reply = request(
        live.port,
        "GET",
        "/media?path=album/track.m4a",
        headers={**HDR, "Range": "bytes=10-19"},
    )
    assert reply.status == 206
    assert reply.body == TRACK[10:20]
    assert reply.headers["content-range"] == "bytes 10-19/1000"
    assert reply.headers["content-length"] == "10"


def test_range_open_ended_and_suffix(live: Live) -> None:
    open_end = request(
        live.port,
        "GET",
        "/media?path=album/track.m4a",
        headers={**HDR, "Range": "bytes=990-"},
    )
    assert open_end.body == TRACK[990:]
    suffix = request(
        live.port,
        "GET",
        "/media?path=album/track.m4a",
        headers={**HDR, "Range": "bytes=-5"},
    )
    assert suffix.status == 206
    assert suffix.body == TRACK[-5:]
    assert suffix.headers["content-range"] == "bytes 995-999/1000"


def test_unsatisfiable_range_is_416(live: Live) -> None:
    reply = request(
        live.port,
        "GET",
        "/media?path=album/track.m4a",
        headers={**HDR, "Range": "bytes=5000-"},
    )
    assert reply.status == 416
    assert reply.headers["content-range"] == "bytes */1000"


def test_head_sends_headers_without_body(live: Live) -> None:
    reply = request(live.port, "HEAD", "/media?path=album/track.m4a", headers=HDR)
    assert reply.status == 200
    assert reply.headers["content-length"] == "1000"
    assert reply.body == b""


def test_missing_path_param_is_400(live: Live) -> None:
    assert request(live.port, "GET", "/media", headers=HDR).status == 400


def test_traversal_is_refused(live: Live, tmp_path: Path) -> None:
    secret = tmp_path / "secret.txt"
    secret.write_text("top secret")
    attempts = [
        "../secret.txt",
        "album/../../secret.txt",
        str(secret),
        "/etc/passwd",
        "album/track.m4a\x00.txt",
    ]
    for rel in attempts:
        assert _get(live, rel) == 404, rel


def test_encoded_dots_are_refused(live: Live) -> None:
    path = "/media?path=%2e%2e%2fsecret.txt"
    assert request(live.port, "GET", path, headers=HDR).status == 404


def test_symlink_escaping_root_is_refused(live: Live, tmp_path: Path) -> None:
    outside = tmp_path / "outside.m4a"
    outside.write_bytes(b"nope")
    (live.media_root / "link.m4a").symlink_to(outside)
    assert _get(live, "link.m4a") == 404


def test_directory_is_not_served(live: Live) -> None:
    assert _get(live, "album") == 404

"""Static serving of the Flutter web build (no token: first load has none)."""

from __future__ import annotations

from conftest import INDEX_HTML, WASM, Live
from http_util import request


def test_root_serves_index_without_token(live: Live) -> None:
    reply = request(live.port, "GET", "/")
    assert reply.status == 200
    assert reply.body == INDEX_HTML
    assert reply.headers["content-type"] == "text/html"
    assert reply.headers["cache-control"] == "no-cache"


def test_wasm_content_type(live: Live) -> None:
    reply = request(live.port, "GET", "/canvaskit/canvaskit.wasm")
    assert reply.status == 200
    assert reply.body == WASM
    assert reply.headers["content-type"] == "application/wasm"


def test_query_string_is_ignored(live: Live) -> None:
    assert request(live.port, "GET", "/index.html?v=1").status == 200


def test_missing_file_is_404(live: Live) -> None:
    reply = request(live.port, "GET", "/nope.js")
    assert reply.status == 404
    assert reply.json() == {"error": {"code": "not_found", "message": "not found"}}


def test_traversal_out_of_web_root_is_refused(live: Live) -> None:
    (live.web_root.parent / "secret.txt").write_text("x")
    for path in ("/../secret.txt", "/%2e%2e/secret.txt", "/canvaskit/../../secret.txt"):
        assert request(live.port, "GET", path).status == 404, path


def test_media_file_not_reachable_via_static(live: Live) -> None:
    assert request(live.port, "GET", "/../music/album/track.m4a").status == 404

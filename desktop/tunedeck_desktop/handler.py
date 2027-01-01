"""Request routing: static web build, /api/call, /media, /cover."""

from __future__ import annotations

import hmac
import json
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler
from typing import TYPE_CHECKING, Any, override
from urllib.parse import SplitResult, parse_qs, unquote, urlsplit

from tunedeck_desktop.files import content_type, copy_range, resolve_under
from tunedeck_desktop.ranges import UnsatisfiableRangeError, parse_range

if TYPE_CHECKING:
    from pathlib import Path

    from tunedeck_desktop.server import AppConfig, TunedeckServer

# Header the Flutter app sends on every API call. Media elements cannot set
# headers, so /media also accepts the same token as the `token` query param.
TOKEN_HEADER = "X-Tunedeck-Token"  # noqa: S105 - a header name, not a secret
MAX_BODY = 1024 * 1024
# Wrapper-level failures use the DOCS-api.md error shape so the Dart Backend
# parses one format; codes are limited to the contract's list.
_ERROR_CODES = {
    HTTPStatus.NOT_FOUND: "not_found",
    HTTPStatus.BAD_REQUEST: "bad_params",
    HTTPStatus.METHOD_NOT_ALLOWED: "bad_params",
    HTTPStatus.REQUEST_ENTITY_TOO_LARGE: "bad_params",
}


class Handler(BaseHTTPRequestHandler):
    """One HTTP request against the wrapper."""

    server: TunedeckServer
    protocol_version = "HTTP/1.1"

    @property
    def config(self) -> AppConfig:
        """The server-wide app config."""
        return self.server.config

    @override
    def log_message(self, format: str, *args: Any) -> None:
        """Stay silent: request lines carry the media token in the query."""

    def do_GET(self) -> None:
        """Serve media or the static web build."""
        self._route_read(send_body=True)

    def do_HEAD(self) -> None:
        """Like GET, headers only."""
        self._route_read(send_body=False)

    def do_POST(self) -> None:
        """Only /api/call accepts POST."""
        url = urlsplit(self.path)
        if url.path != "/api/call":
            self._error(HTTPStatus.NOT_FOUND, "not found")
        elif not self._token_ok(self.headers.get(TOKEN_HEADER)):
            self._error(HTTPStatus.UNAUTHORIZED, "unauthorized")
        else:
            self._api_call()

    def _route_read(self, *, send_body: bool) -> None:
        url = urlsplit(self.path)
        if url.path == "/api/call":
            self._error(HTTPStatus.METHOD_NOT_ALLOWED, "use POST")
        elif url.path == "/media":
            self._media(url, send_body=send_body)
        elif url.path == "/cover":
            self._cover(url, send_body=send_body)
        else:
            rel = unquote(url.path).lstrip("/") or "index.html"
            self._serve(resolve_under(self.config.web_root, rel), send_body=send_body)

    def _token_ok(self, presented: str | None) -> bool:
        expected = self.config.token.encode()
        return presented is not None and hmac.compare_digest(
            presented.encode(), expected
        )

    def _media(self, url: SplitResult, *, send_body: bool) -> None:
        query = parse_qs(url.query)
        presented = self.headers.get(TOKEN_HEADER) or query.get("token", [None])[0]
        if not self._token_ok(presented):
            self._error(HTTPStatus.UNAUTHORIZED, "unauthorized")
            return
        paths = query.get("path")
        if not paths:
            self._error(HTTPStatus.BAD_REQUEST, "missing path")
            return
        self._serve(
            resolve_under(self.config.media_root, paths[0]), send_body=send_body
        )

    def _cover(self, url: SplitResult, *, send_body: bool) -> None:
        query = parse_qs(url.query)
        if not self._token_ok(query.get("token", [None])[0]):
            self._error(HTTPStatus.UNAUTHORIZED, "unauthorized")
            return
        found = self.config.cover(query.get("url", [""])[0])
        if found is None:
            self._error(HTTPStatus.NOT_FOUND, "no cover")
            return
        kind, body = found
        self.send_response(HTTPStatus.OK)
        self.send_header("Content-Type", kind)
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "private, max-age=86400")
        self.end_headers()
        if send_body:
            self.wfile.write(body)

    def _serve(self, target: Path | None, *, send_body: bool) -> None:
        if target is None:
            self._error(HTTPStatus.NOT_FOUND, "not found")
            return
        size = target.stat().st_size
        try:
            rng = parse_range(self.headers.get("Range"), size)
        except UnsatisfiableRangeError:
            self.send_response(HTTPStatus.REQUESTED_RANGE_NOT_SATISFIABLE)
            self.send_header("Content-Range", f"bytes */{size}")
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        start, length = (rng.start, rng.length) if rng else (0, size)
        self.send_response(HTTPStatus.PARTIAL_CONTENT if rng else HTTPStatus.OK)
        self.send_header("Content-Type", content_type(target))
        self.send_header("Content-Length", str(length))
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Cache-Control", "no-cache")
        if rng:
            self.send_header("Content-Range", f"bytes {rng.start}-{rng.end}/{size}")
        self.end_headers()
        if send_body:
            with target.open("rb") as fh:
                fh.seek(start)
                copy_range(fh, self.wfile, length)

    def _api_call(self) -> None:
        try:
            length = int(self.headers.get("Content-Length") or "0")
        except ValueError:
            length = -1
        if length < 0:
            self._error(HTTPStatus.BAD_REQUEST, "bad Content-Length")
            return
        if length > MAX_BODY:
            self._error(HTTPStatus.REQUEST_ENTITY_TOO_LARGE, "body too large")
            return
        request = _parse_call(self.rfile.read(length))
        if request is None:
            self._error(HTTPStatus.BAD_REQUEST, "expected {method, params}")
            return
        try:
            result = self.config.core_call(*request)
        except Exception as exc:  # noqa: BLE001 - any core failure -> UI message
            self._error(
                HTTPStatus.INTERNAL_SERVER_ERROR, f"{type(exc).__name__}: {exc}"
            )
            return
        self._json(HTTPStatus.OK, result)

    def _error(self, status: HTTPStatus, message: str) -> None:
        # An unread request body would desync keep-alive; just close.
        self.close_connection = True
        code = _ERROR_CODES.get(status, "internal")
        self._json(status, {"error": {"code": code, "message": message}})

    def _json(self, status: HTTPStatus, payload: dict[str, Any]) -> None:
        body = json.dumps(payload).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def _parse_call(raw: bytes) -> tuple[str, dict[str, Any]] | None:
    """Validate an API body: {"method": str, "params"?: object}."""
    try:
        payload = json.loads(raw)
    except ValueError:
        return None
    if not isinstance(payload, dict):
        return None
    method, params = payload.get("method"), payload.get("params", {})
    if not isinstance(method, str) or not isinstance(params, dict):
        return None
    return method, params

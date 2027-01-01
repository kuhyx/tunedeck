"""The whole host surface: `configure(config)` once, then `call(method, params)`.

Contract: /DOCS-api.md (method names, params, shapes, error codes). `call`
never raises; failures are {"error": {"code", "message"}}. When the host
says youtube_available=False, YouTube methods fail with youtube_unavailable
before any client, module or socket is touched.
"""

from __future__ import annotations

import json
import sys
import threading
import traceback
from collections.abc import Callable, Mapping
from dataclasses import dataclass
from typing import Any

import requests
from ytmusicapi.exceptions import YTMusicError, YTMusicServerError, YTMusicUserError

from tunedeck_core import artist as art
from tunedeck_core import audit, extract, radio, shrink, ytdetails
from tunedeck_core import handlers as h
from tunedeck_core import handlers_local as local
from tunedeck_core import handlers_prefs as prefs
from tunedeck_core import jsonfile as _jf
from tunedeck_core import youtube as yt
from tunedeck_core import ytmusic as m
from tunedeck_core.core import Core, CoreConfig, Deps
from tunedeck_core.errors import (
    BadParams,
    CoreError,
    ExtractFailed,
    Internal,
    NetworkError,
    NotLoggedIn,
)

__all__ = [
    "METHODS",
    "BadParams",
    "ExtractFailed",
    "NotLoggedIn",
    "call",
    "call_json",
    "configure",
    "configure_json",
    "reset",
]

JsonDict = dict[str, Any]
Handler = Callable[[Core, Mapping[str, Any]], JsonDict]


@dataclass(frozen=True)
class Method:
    """A handler plus whether it needs YouTube (bool, or decided from params)."""

    handler: Handler
    needs_youtube: bool | Callable[[Mapping[str, Any]], bool]

    def gated(self, params: Mapping[str, Any]) -> bool:
        """Return True when this call must be refused if YouTube is unavailable."""
        if callable(self.needs_youtube):
            return self.needs_youtube(params)
        return self.needs_youtube


def _yt(handler: Handler) -> Method:
    return Method(handler, needs_youtube=True)


def _local(handler: Handler) -> Method:
    return Method(handler, needs_youtube=False)


# YouTube refuses the login itself (ytmusicapi quotes the status in its message).
REFUSED_LOGIN = "HTTP 401"

METHODS: dict[str, Method] = {
    "capabilities": _local(h.capabilities),
    "ytdlp_version": _local(h.ytdlp_version),
    "ytdlp_update": _yt(h.ytdlp_update),
    "auth_status": _yt(m.auth_status),
    "auth_set_cookies": _yt(m.auth_set_cookies),
    "auth_logout": _local(m.auth_logout),
    "search_music": _yt(m.search_music),
    "browse": _yt(m.browse),
    "artist": _yt(art.artist),
    "artist_section": _yt(art.artist_section),
    "channel": _yt(yt.channel),
    "search_youtube": _yt(yt.search_youtube),
    "home": _yt(m.home),
    "liked_songs": _yt(m.liked_songs),
    "library_playlists": _yt(m.library_playlists),
    "playlist": _yt(m.playlist),
    "rate_song": _yt(m.rate_song),
    "create_playlist": _yt(m.create_playlist),
    "add_playlist_items": _yt(m.add_playlist_items),
    "remove_playlist_items": _yt(m.remove_playlist_items),
    "add_history_item": _yt(m.add_history_item),
    "radio": _yt(radio.radio),
    "extract_audio": _yt(extract.extract_audio),
    "download_start": Method(h.download_start, h.needs_youtube_for_download),
    "download_status": _local(h.download_status),
    "downloads_list": _local(h.downloads_list),
    "audit_downloads": _yt(audit.audit_downloads),
    "downloads_shrink": _local(shrink.downloads_shrink),
    "rss_search": _local(h.rss_search),
    "rss_subscribe": _local(h.rss_subscribe),
    "rss_unsubscribe": _local(h.rss_unsubscribe),
    "rss_subscriptions": _local(h.rss_subscriptions),
    "rss_episodes": _local(h.rss_episodes),
    "sponsor_segments": _yt(prefs.sponsor_segments),
    "settings_get": _local(prefs.settings_get),
    "settings_set": _local(prefs.settings_set),
    "queue_get": _local(prefs.queue_get),
    "queue_set": _local(prefs.queue_set),
    # Downloads power-user view: deletion + the saved sort/filter/query.
    "delete_local": _local(local.delete_local),
    "downloads_view_get": _local(prefs.downloads_view_get),
    "downloads_view_set": _local(prefs.downloads_view_set),
    # Per-item resume points (episodes, long videos).
    "position_get": _local(prefs.position_get),
    "position_set": _local(prefs.position_set),
}

# Search metadata: per-video details the flat search rows lack.
METHODS |= {
    "video_details": _yt(ytdetails.video_details),
}

_core: Core | None = None
_core_lock = threading.Lock()


def configure(config: Mapping[str, Any], deps: Deps | None = None) -> None:
    """(Re)configure the process-wide core. Keys: see CoreConfig.from_mapping."""
    global _core  # noqa: PLW0603 - the single core instance hosts talk to
    core = Core(CoreConfig.from_mapping(config), deps or Deps())
    with _core_lock:
        _core = core


def reset() -> None:
    """Drop the configured core (tests, host shutdown)."""
    global _core  # noqa: PLW0603
    _jf.set_mirror(None, None)
    with _core_lock:
        _core = None


def _error(code: str, message: str) -> JsonDict:
    return {"error": {"code": code, "message": message}}


def _translate(exc: Exception) -> CoreError:
    """Third-party exceptions -> contract codes (order: most specific first)."""
    if isinstance(exc, CoreError):
        return exc
    if isinstance(exc, YTMusicUserError):
        return BadParams(str(exc))
    if isinstance(exc, YTMusicServerError) and REFUSED_LOGIN in str(exc):
        return NotLoggedIn("YouTube Music asks to sign in again")
    if isinstance(exc, YTMusicServerError | requests.RequestException):
        return NetworkError(str(exc))
    if isinstance(exc, YTMusicError):
        return ExtractFailed(str(exc))
    return Internal(f"{type(exc).__name__}: {exc}")


def call(method: str, params: Mapping[str, Any]) -> JsonDict:
    """Dispatch one contract method; always returns a JSON-safe dict."""
    core = _core
    if core is None:
        return _error("internal", "core not configured")
    try:
        spec = METHODS.get(method)
        if spec is None:
            msg = f"unknown method {method!r}"
            raise BadParams(msg)  # noqa: TRY301 - same mapping path as handler errors
        if spec.gated(params):
            core.require_youtube()
        return spec.handler(core, params)
    except Exception as exc:  # noqa: BLE001 - the host must always get a dict
        err = _translate(exc)
        _print_failure(method, err.code, exc)
        return _error(err.code, str(err))


def _print_failure(method: str, code: str, exc: Exception) -> None:
    """Traceback to stderr (Chaquopy: logcat), never the params (secrets)."""
    print(f"tunedeck core: {method} failed ({code})", file=sys.stderr)  # noqa: T201
    traceback.print_exception(exc, file=sys.stderr)


def _load_object(raw: str) -> JsonDict:
    try:
        value = json.loads(raw) if raw.strip() else {}
    except ValueError as exc:
        msg = f"params are not JSON: {exc}"
        raise BadParams(msg) from exc
    if not isinstance(value, dict):
        msg = "params must be a JSON object"
        raise BadParams(msg)
    return value


def call_json(method: str, params_json: str) -> str:
    """String-in/string-out wrapper for the Android MethodChannel bridge."""
    try:
        params = _load_object(params_json)
    except BadParams as exc:
        return json.dumps(_error(exc.code, str(exc)))
    return json.dumps(call(method, params))


def configure_json(config_json: str) -> str:
    """Wrap configure for string hosts: {"ok": true} or an error object."""
    try:
        configure(_load_object(config_json))
    except CoreError as exc:
        return json.dumps(_error(exc.code, str(exc)))
    return json.dumps({"ok": True})

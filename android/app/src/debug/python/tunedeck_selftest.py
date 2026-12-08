"""DEBUG BUILDS ONLY: fault switches for the adb device checks.

`SelfTestReceiver` routes every `fault_*` method here (`dispatch`), each with
a JSON object of params; the answer is the switch's new state as JSON.

- `fault_title_lookup {"on": bool, "tag": str}`: every original-title lookup
  (oEmbed, the no-hl /player, yt-dlp in the video's language, the Data API)
  fails as one dead lookup would, so `check_android_e2e.sh title_fail` can show
  a play still starting with the extractor title and logging
  `title_original ok:false`. A real outage cannot do that: the lookups share
  YouTube's hosts with extraction. The switch replaces `original_title._cached`,
  the one entry both plays and `retag` go through, so an earlier success in the
  cache cannot hide it. `tag` lands in the error text so a check can find its
  own latency record.
- `fault_stream {"video_id": str}` (empty id: off): every `extract_audio` of
  that video answers a googlevideo URL with a stale `expire`, so the signed URL
  gets HTTP 403 and the player sees the same Source error an expired stream
  gives, on the first open and on its re-resolve.
- `fault_raise {"method": str, "video_id": str, "code": "internal" |
  "extract_failed" | "network", "message": str}` (empty method: off): that core
  method raises for that video (any video when the id is empty): `internal` as
  an unexpected RuntimeError, `extract_failed` as yt-dlp's own error text,
  `network` as the same text classified like a real yt-dlp failure (a
  connection failure comes out as `network`).
- `fault_history_untracked {"on": bool}`: the history call runs as if logged
  in, against a song with no `playbackTracking` (what get_song answers for
  some videos); the ping, which would raise KeyError there, records the call.

Release APKs do not ship this file.
"""

# ruff: noqa: INP001 - a top-level Chaquopy module, like tunedeck_host.py
from __future__ import annotations

import json
import re
from dataclasses import dataclass
from typing import Any

from tunedeck_core import api, original_title, ytmusic
from tunedeck_core.api import Method
from tunedeck_core.core import Core
from tunedeck_core.errors import ExtractFailed
from tunedeck_core.oembed import Original, OriginalMissing
from tunedeck_core.ytdlp_errors import classify

_REAL_TITLE = original_title._cached  # noqa: SLF001 - the seam this switch replaces
_REAL_AUTHED = ytmusic._authed  # noqa: SLF001 - the history call's login seam
_REAL_METHODS = dict(api.METHODS)
_STALE_EXPIRE = "expire=1000000000"  # 2001: googlevideo answers 403

# Video ids the fake history client was asked for (get_song) and pinged.
history_songs: list[str] = []
history_pings: list[str] = []


def title_lookup_fault(on: bool, tag: str) -> str:  # noqa: FBT001 - called from Kotlin
    """Turn the title-lookup fault on or off; returns the new state as JSON."""

    def failing(_core: Core, video_id: str) -> Original:
        msg = f"selftest fault {tag}: every title lookup off for {video_id}"
        raise OriginalMissing(msg)

    original_title._cached = failing if on else _REAL_TITLE  # noqa: SLF001
    return json.dumps({"fault_title_lookup": on, "tag": tag})


@dataclass
class _Faults:
    """What the core-method wrappers do; all off by default."""

    stream_video: str = ""
    raise_method: str = ""
    raise_video: str = ""
    raise_code: str = "internal"
    raise_message: str = ""


_faults = _Faults()


def _guarded(name: str, real: Any) -> Any:
    """[real] behind the stream and raise faults."""

    def handler(core: Core, params: dict[str, Any]) -> dict[str, Any]:
        f = _faults
        video = params.get("video_id")
        if name == f.raise_method and (not f.raise_video or video == f.raise_video):
            if f.raise_code == "extract_failed":
                raise ExtractFailed(f.raise_message)
            if f.raise_code == "network":
                raise classify(RuntimeError(f.raise_message))
            raise RuntimeError(f.raise_message)
        out = real(core, params)
        if name == "extract_audio" and f.stream_video and video == f.stream_video and "url" in out:
            url = re.sub(r"expire=\d+", _STALE_EXPIRE, out["url"])
            out = {**out, "url": url if url != out["url"] else f"{url}&{_STALE_EXPIRE}"}
        return out

    return handler


def _install() -> None:
    """Route every core method through [_guarded] (once; a no-op while off)."""
    for name, real in _REAL_METHODS.items():
        if api.METHODS.get(name) is real:
            api.METHODS[name] = Method(_guarded(name, real.handler), real.needs_youtube)


def stream_fault(video_id: str) -> dict[str, Any]:
    """`extract_audio` of [video_id] answers a URL googlevideo refuses ("": off)."""
    _install()
    _faults.stream_video = video_id
    return {"fault_stream": video_id}


def raise_fault(method: str, video_id: str, code: str, message: str) -> dict[str, Any]:
    """Core [method] raises for [video_id] (every video when empty; "" method: off)."""
    _install()
    _faults.raise_method, _faults.raise_video = method, video_id
    _faults.raise_code, _faults.raise_message = code, message
    return {"fault_raise": method, "video_id": video_id, "code": code}


class _UntrackedClient:
    """get_song without playbackTracking; the ping as ytmusicapi does it."""

    def get_song(self, video_id: str) -> dict[str, Any]:
        history_songs.append(video_id)
        return {"videoDetails": {"videoId": video_id}, "playabilityStatus": {"status": "OK"}}

    def add_history_item(self, song: dict[str, Any]) -> Any:
        history_pings.append(song["videoDetails"]["videoId"])
        return song["playbackTracking"]["videostatsPlaybackUrl"]  # KeyError, like ytmusicapi


def history_fault(on: bool) -> dict[str, Any]:  # noqa: FBT001
    """Run the history call logged in, against an untracked song."""
    client = _UntrackedClient()
    ytmusic._authed = (lambda _core: client) if on else _REAL_AUTHED  # noqa: SLF001
    return {"fault_history_untracked": on, "songs": history_songs, "pings": history_pings}


def dispatch(method: str, params_json: str) -> str:
    """One `fault_*` call from SelfTestReceiver; the new state as JSON."""
    params = json.loads(params_json or "{}")
    if method == "fault_title_lookup":
        return title_lookup_fault(bool(params.get("on")), str(params.get("tag", "")))
    if method == "fault_stream":
        state = stream_fault(str(params.get("video_id", "")))
    elif method == "fault_raise":
        state = raise_fault(
            str(params.get("method", "")),
            str(params.get("video_id", "")),
            str(params.get("code", "internal")),
            str(params.get("message", "selftest fault")),
        )
    elif method == "fault_history_untracked":
        state = history_fault(bool(params.get("on")))
    else:
        msg = f"unknown fault {method!r}"
        raise ValueError(msg)
    return json.dumps(state)

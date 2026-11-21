"""Pure helpers for the InnerTube `/player` fast path: request shape and answer parsing.

Split out of `innertube` (which owns the HTTP, cooldown and visitor state) to
keep both under the line cap.
"""

from __future__ import annotations

from collections.abc import Mapping
from typing import Any
from urllib.parse import parse_qs, urlparse

from tunedeck_core import audiotrack as at
from tunedeck_core.innertube_clients import Client

BOT_MARKERS = ("not a bot", "sign in to confirm", "unusual traffic")
AGE_GATE = "confirm your age"


def is_bot_check(status: Mapping[str, Any]) -> bool:
    """Tell a bot check (rate limit) from an age gate on one video."""
    reason = f"{status.get('reason', '')} {status.get('messages', '')}".lower()
    # "Sign in to confirm your age" is an age gate for one video, not a block.
    return AGE_GATE not in reason and any(marker in reason for marker in BOT_MARKERS)


def _quality(_index: int, fmt: Mapping[str, Any]) -> tuple[bool, int]:
    return str(fmt["mimeType"]).startswith("audio/mp4"), int(fmt.get("bitrate") or 0)


def pick_audio(formats: list[Mapping[str, Any]]) -> at.Choice | None:
    """Audio-only streams with a plain, unthrottled URL, chosen by the track classifier."""
    usable = []
    for fmt in formats:
        mime = str(fmt.get("mimeType", ""))
        url = fmt.get("url")
        if not mime.startswith("audio/") or not isinstance(url, str):
            continue
        if "n" in parse_qs(urlparse(url).query):  # throttled without JS: yt-dlp's job
            continue
        usable.append((fmt, at.innertube_track(fmt)))
    return at.choose(usable, _quality)


def thumbnail(details: Mapping[str, Any]) -> str | None:
    """Return the largest thumbnail URL, if any."""
    thumbs = (details.get("thumbnail") or {}).get("thumbnails") or []
    return str(thumbs[-1]["url"]) if thumbs and thumbs[-1].get("url") else None


def duration(details: Mapping[str, Any]) -> int | None:
    """Return `lengthSeconds` as an int, or None when missing or malformed."""
    raw = details.get("lengthSeconds")
    return int(raw) if raw is not None and str(raw).isdigit() else None


def player_body(
    client: Client, video_id: str, visitor: str | None, hl: str | None
) -> dict[str, Any]:
    """Build a `/player` request body; `hl=None` leaves the field out (YouTube picks)."""
    return {
        "context": {
            "client": {
                **client.context,
                **({"hl": hl} if hl else {}),
                **({"visitorData": visitor} if visitor else {}),
            }
        },
        "videoId": video_id,
        "contentCheckOk": True,
        "racyCheckOk": True,
        "playbackContext": {"contentPlaybackContext": {"html5Preference": "HTML5_PREF_WANTS"}},
    }


def player_headers(client: Client, visitor: str | None) -> dict[str, str]:
    """Build the `/player` request headers for one client."""
    return {
        "Content-Type": "application/json",
        "X-YouTube-Client-Name": str(client.client_id),
        "X-YouTube-Client-Version": str(client.context.get("clientVersion", "")),
        "Origin": "https://www.youtube.com",
        "User-Agent": client.user_agent,
        **({"X-Goog-Visitor-Id": visitor} if visitor else {}),
    }


def text(node: Any) -> str:
    """Flatten an InnerTube text node (`simpleText` or `runs`) or a plain string."""
    if isinstance(node, str):
        return node
    if not isinstance(node, Mapping):
        return ""
    if isinstance(node.get("simpleText"), str):
        return str(node["simpleText"])
    runs = node.get("runs")
    return (
        "".join(str(r.get("text", "")) for r in runs if isinstance(r, Mapping))
        if isinstance(runs, list)
        else ""
    )

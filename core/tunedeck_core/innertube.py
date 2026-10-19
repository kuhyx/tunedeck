"""Fast path: one direct InnerTube `/player` request instead of a yt-dlp run.

A yt-dlp extraction builds a YoutubeDL, fetches pages and may solve JS
challenges (~20 s on a phone). Some InnerTube clients answer with plain
playable audio URLs that need neither JS nor a PO token; one POST (~0.3 s)
is enough. Anything unusual (cipher-only formats, `n` throttling, login,
age gate, live without HLS, only AI-dubbed audio) is a *miss* and the caller
falls back to yt-dlp.
Bot checks and HTTP 429 are *rate limits*: the extractor stops talking to
YouTube for a while.
"""

from __future__ import annotations

import threading
import time
from collections.abc import Callable, Mapping
from typing import Any
from urllib.parse import parse_qs, urlparse

from tunedeck_core import audiotrack as at
from tunedeck_core.errors import ExtractFailed, NetworkError
from tunedeck_core.innertube_clients import DEFAULT_CLIENTS, Client, client_for

PLAYER_URL = "https://www.youtube.com/youtubei/v1/player?prettyPrint=false"
COOLDOWN_S = 300.0
BOT_MARKERS = ("not a bot", "sign in to confirm", "unusual traffic")
AGE_GATE = "confirm your age"

HttpPost = Callable[[str, Mapping[str, Any], Mapping[str, str]], Mapping[str, Any]]


class FastPathMiss(ExtractFailed):
    """InnerTube had no usable audio URL; yt-dlp may still have one."""


class OnlyAiDub(FastPathMiss):
    """Every track this client offered is banned (AI dub / descriptive); `info` plays it."""

    def __init__(self, message: str, info: dict[str, Any]) -> None:
        """Keep the dub's StreamInfo: rule 4 still plays it when nothing else exists."""
        super().__init__(message)
        self.info = info


class RateLimited(ExtractFailed):
    """HTTP 429 / bot check: stop asking for a while (message starts `rate limited`)."""


def _is_bot_check(status: Mapping[str, Any]) -> bool:
    reason = f"{status.get('reason', '')} {status.get('messages', '')}".lower()
    # "Sign in to confirm your age" is an age gate for one video, not a block.
    return AGE_GATE not in reason and any(marker in reason for marker in BOT_MARKERS)


def _quality(_index: int, fmt: Mapping[str, Any]) -> tuple[bool, int]:
    return str(fmt["mimeType"]).startswith("audio/mp4"), int(fmt.get("bitrate") or 0)


def _pick(formats: list[Mapping[str, Any]]) -> at.Choice | None:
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


def _thumbnail(details: Mapping[str, Any]) -> str | None:
    thumbs = (details.get("thumbnail") or {}).get("thumbnails") or []
    return str(thumbs[-1]["url"]) if thumbs and thumbs[-1].get("url") else None


def _duration(details: Mapping[str, Any]) -> int | None:
    raw = details.get("lengthSeconds")
    return int(raw) if raw is not None and str(raw).isdigit() else None


class Innertube:
    """Direct `/player` requests with a shared visitor id and a rate-limit cooldown."""

    def __init__(
        self,
        post: HttpPost,
        clients: tuple[str, ...] = DEFAULT_CLIENTS,
        clock: Callable[[], float] = time.monotonic,
    ) -> None:
        """Bind the POST transport; `clients` are tried in order."""
        self._post = post
        self._clients = clients
        self._clock = clock
        self._visitor: str | None = None
        self._warmup = threading.Lock()
        self._pause_until = 0.0

    def cooling_down(self) -> bool:
        """Whether a rate limit was seen recently (no requests are sent then)."""
        return self._clock() < self._pause_until

    def _cool_down(self, why: str) -> RateLimited:
        self._pause_until = self._clock() + COOLDOWN_S
        msg = f"rate limited by YouTube ({why}); innertube paused {COOLDOWN_S:.0f}s"
        return RateLimited(msg)

    def extract(self, video_id: str, clients: tuple[str, ...] | None = None) -> dict[str, Any]:
        """StreamInfo for `video_id`; FastPathMiss or RateLimited when there is none."""
        if self.cooling_down():
            msg = "rate limited: innertube is cooling down"
            raise RateLimited(msg)
        last: ExtractFailed = FastPathMiss("no innertube client configured")
        dub: OnlyAiDub | None = None
        for name in self._clients if clients is None else clients:
            try:
                return self._extract_with(client_for(name), video_id)
            except OnlyAiDub as only:  # another client may still have the original
                dub = dub or only
            except FastPathMiss as miss:
                last = miss
        raise dub or last

    def _extract_with(self, client: Client, video_id: str) -> dict[str, Any]:
        if self._visitor is not None:
            return self._attempt(client, video_id)
        with self._warmup:  # concurrent first requests would all be identity-less
            return self._attempt(client, video_id)

    def _attempt(self, client: Client, video_id: str) -> dict[str, Any]:
        had_visitor = self._visitor is not None
        data = self._request(client, video_id)
        if not had_visitor and self._visitor and _is_bot_check(data.get("playabilityStatus") or {}):
            # A request with no visitor id is bot-checked, but its answer
            # hands us one: ask again as that visitor (what a browser does).
            data = self._request(client, video_id)
        return self._parse(client, video_id, data)

    def _request(self, client: Client, video_id: str) -> Mapping[str, Any]:
        visitor = self._visitor
        body = {
            "context": {
                "client": {
                    **client.context,
                    "hl": "en",
                    **({"visitorData": visitor} if visitor else {}),
                }
            },
            "videoId": video_id,
            "contentCheckOk": True,
            "racyCheckOk": True,
            "playbackContext": {"contentPlaybackContext": {"html5Preference": "HTML5_PREF_WANTS"}},
        }
        headers = {
            "Content-Type": "application/json",
            "X-YouTube-Client-Name": str(client.client_id),
            "X-YouTube-Client-Version": str(client.context.get("clientVersion", "")),
            "Origin": "https://www.youtube.com",
            "User-Agent": client.user_agent,
            **({"X-Goog-Visitor-Id": visitor} if visitor else {}),
        }
        try:
            data = self._post(PLAYER_URL, body, headers)
        except NetworkError as exc:
            if exc.status == 429:  # noqa: PLR2004 - HTTP Too Many Requests
                raise self._cool_down("HTTP 429") from exc  # noqa: TRY003, EM101
            msg = f"innertube {client.name}: {exc}"
            raise FastPathMiss(msg) from exc
        learned = (data.get("responseContext") or {}).get("visitorData")
        if isinstance(learned, str) and learned:
            self._visitor = learned
        return data

    def _parse(self, client: Client, video_id: str, data: Mapping[str, Any]) -> dict[str, Any]:
        status = data.get("playabilityStatus") or {}
        if _is_bot_check(status):
            raise self._cool_down("bot check")  # noqa: TRY003, EM101
        if status.get("status") != "OK":
            msg = f"innertube {client.name}: {status.get('status')} {status.get('reason', '')}"
            raise FastPathMiss(msg.strip())
        details = data.get("videoDetails") or {}
        streaming = data.get("streamingData") or {}
        info: dict[str, Any] = {
            "headers": {"User-Agent": client.user_agent},
            "title": str(details.get("title") or ""),
            "duration_s": _duration(details),
            "thumbnail": _thumbnail(details),
            "source": "innertube",
        }
        # Only a running live stream takes the HLS manifest (it has no dubs); a
        # VOD always goes through the track classifier below.
        if details.get("isLive"):
            if not streaming.get("hlsManifestUrl"):
                msg = f"innertube {client.name}: live without an HLS manifest"
                raise FastPathMiss(msg)
            return {
                **info,
                "url": streaming["hlsManifestUrl"],
                "mime": "application/x-mpegURL",
                "live": True,
                "ai_dub": False,
                at.AUDIO_TRACK: at.no_track_event(),
            }
        choice = _pick(streaming.get("adaptiveFormats") or [])
        if choice is None:
            msg = f"innertube {client.name}: no plain audio URL for {video_id}"
            raise FastPathMiss(msg)
        fmt = choice.fmt
        info |= {"url": fmt["url"], "mime": str(fmt["mimeType"]).split(";")[0], "live": False}
        info |= {"ai_dub": choice.ai_dub, at.AUDIO_TRACK: choice.event()}
        if choice.banned:
            msg = f"innertube {client.name}: only AI-dubbed audio for {video_id}"
            raise OnlyAiDub(msg, info)
        return info

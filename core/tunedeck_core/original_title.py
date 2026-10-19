"""Rule 8: correct played, downloaded and stored titles to the oEmbed original.

Applied where a title leaves the core for good: StreamInfo (extract_audio),
a download's tags + downloads.json entry, and `retag` (old downloads). List
rows (search, channel, browse, artist pages) keep the extractor's title:
correcting them would cost one request per row, and the spec allows them.
Description: no core method returns one, so there is nothing to correct.
A failed lookup never fails the play or download; it keeps the extractor's
title and logs `{event: "title_original", video_id, ok: false, error}`.
"""

from __future__ import annotations

import threading
from collections.abc import Mapping
from pathlib import Path
from typing import Any

from tunedeck_core import oembed, tagging
from tunedeck_core.core import Core
from tunedeck_core.oembed import Original, OriginalMissing

JsonDict = dict[str, Any]
# How long a play waits for oEmbed after extraction finished (they run in
# parallel). A late answer still lands in the cache for the next play.
PLAY_WAIT_S = 1.5


def _cached(core: Core, video_id: str) -> Original:
    """Successes are cached; OriginalMissing propagates, so failures are retried."""
    return core.originals.get_or_load(video_id, lambda: oembed.fetch(core.deps.http_get, video_id))


def _failed(core: Core, video_id: str, error: str) -> None:
    core.latency(event="title_original", video_id=video_id, ok=False, error=error)


def lookup(core: Core, video_id: str) -> Original | None:
    """Return the original title/author, or None (and a title_original event) when unknown."""
    try:
        return _cached(core, video_id)
    except OriginalMissing as exc:
        _failed(core, video_id, str(exc))
        return None


class Pending:
    """A lookup started before extraction, so a play does not pay for it serially."""

    def __init__(self, core: Core, video_id: str) -> None:
        """Start the lookup on `core.deps.lookup_spawn` (a thread on the host)."""
        self._core = core
        self._video_id = video_id
        self._done = threading.Event()
        self._value: Original | None = None
        self._error = "lookup crashed"
        core.deps.lookup_spawn(self._run)

    def _run(self) -> None:
        try:
            self._value = _cached(self._core, self._video_id)
        except OriginalMissing as exc:
            self._error = str(exc)
        finally:
            self._done.set()

    def result(self, wait_s: float) -> Original | None:
        """Return the original if ready within `wait_s`; None (logged) otherwise."""
        if not self._done.wait(wait_s):
            _failed(self._core, self._video_id, "timeout")
            return None
        if self._value is None:
            _failed(self._core, self._video_id, self._error)
        return self._value


def stream_info(info: JsonDict, pending: Pending) -> JsonDict:
    """StreamInfo with the original title when it arrived in time."""
    original = pending.result(PLAY_WAIT_S)
    return info | {"title": original.title} if original else info


def download_names(
    info: Mapping[str, Any], original: Original | None, video_id: str
) -> tuple[str, str | None]:
    """(title, artist) for a download's tags and LocalTrack.

    yt-dlp's `track`/`artist` are YouTube Music song metadata (the song, not
    the video title), so they stay first; the original replaces the video
    title and the uploader/channel name, which YouTube may have translated.
    """
    title = info.get("track") or (original.title if original else info.get("title")) or video_id
    channel = original.author if original else None
    artist = info.get("artist") or channel or info.get("uploader") or info.get("channel")
    return str(title), str(artist) if artist else None


def retag(core: Core, track: JsonDict) -> JsonDict | None:
    """Rewrite a YouTube download's title to the original (file tag + downloads.json).

    Only the title atom changes (artist, album and cover stay). Returns the
    updated LocalTrack, or None when nothing changed: not a YouTube download,
    lookup failed, or the stored title is already part of the original (a
    song name taken from music metadata, not a translation). Raises Internal
    when the file cannot be tagged.
    """
    video_id = track.get("video_id")
    if track.get("source") != "youtube" or not video_id:
        return None
    original = lookup(core, str(video_id))
    current = str(track.get("title") or "").casefold()
    if original is None or (current and current in original.title.casefold()):
        return None
    tagging.retitle_m4a(Path(str(track["path"])), original.title)
    updated = {**track, "title": original.title}
    core.downloads.update(updated)
    return updated

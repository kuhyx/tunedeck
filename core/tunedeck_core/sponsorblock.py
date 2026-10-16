"""SponsorBlock segments through the privacy-preserving hashed-prefix API.

Only the first 4 hex digits of sha256(video_id) leave the device; the answer
covers every video sharing that prefix and is filtered here. Lookup order:
in-memory cache, then `<downloads_dir>/<id>.sponsor.json` (written next to a
finished download, so offline playback skips the same segments), then the
network. Successes and 404s ("no segments") are cached; failures are not.
"""

from __future__ import annotations

import hashlib
import json
import re
import threading
from collections.abc import Callable, Mapping
from pathlib import Path
from typing import Any

from tunedeck_core.errors import BadParams, Internal, NetworkError
from tunedeck_core.jsonfile import read_json, write_json

JsonDict = dict[str, Any]
HttpGet = Callable[[str, Mapping[str, str] | None], bytes]

API = "https://sponsor.ajay.app/api/skipSegments/{}"
CATEGORIES = (
    "sponsor",
    "selfpromo",
    "interaction",
    "intro",
    "outro",
    "preview",
    "filler",
    "music_offtopic",
    "exclusive_access",
    "poi_highlight",
    "chapter",
)
ACTION_TYPES = ("skip", "mute", "full", "poi", "chapter")
HTTP_NOT_FOUND = 404
_VIDEO_ID = re.compile(r"[A-Za-z0-9_-]{1,64}")


def _compact(values: tuple[str, ...]) -> str:
    return json.dumps(list(values), separators=(",", ":"))


def _segment(raw: object) -> JsonDict | None:
    """One upstream segment -> the contract shape; None if unusable."""
    if not isinstance(raw, dict):
        return None
    span = raw.get("segment")
    category, action = raw.get("category"), raw.get("actionType")
    if category not in CATEGORIES or action not in ACTION_TYPES:
        return None
    if not isinstance(span, list) or len(span) != 2:  # noqa: PLR2004 - [start, end]
        return None
    if not all(isinstance(v, int | float) for v in span):
        return None
    description = raw.get("description")
    return {
        "category": category,
        "action_type": action,
        "start_s": float(span[0]),
        "end_s": float(span[1]),
        "uuid": str(raw.get("UUID") or ""),
        "description": description if isinstance(description, str) and description else None,
    }


def parse_answer(body: bytes, video_id: str) -> list[JsonDict]:
    """Segments of `video_id` from a hashed-prefix answer, sorted by start."""
    try:
        data = json.loads(body)
    except ValueError as exc:
        msg = f"unusable SponsorBlock answer: {exc}"
        raise NetworkError(msg) from exc
    if not isinstance(data, list):
        msg = "unusable SponsorBlock answer: expected a list"
        raise NetworkError(msg)
    found: list[JsonDict] = []
    for entry in data:
        if isinstance(entry, dict) and entry.get("videoID") == video_id:
            found.extend(s for s in map(_segment, entry.get("segments") or []) if s)
    return sorted(found, key=lambda s: (s["start_s"], s["end_s"]))


class SponsorBlock:
    """Per-process segment cache in front of the sidecar files and the API."""

    def __init__(self, http_get: HttpGet, downloads_dir: Path) -> None:
        """Fetch with `http_get`; sidecars live in `downloads_dir`."""
        self._get = http_get
        self._dir = downloads_dir
        self._cache: dict[str, list[JsonDict]] = {}
        self._lock = threading.Lock()

    def sidecar(self, video_id: str) -> Path:
        """Where the segment list of a downloaded video is kept."""
        if not _VIDEO_ID.fullmatch(video_id):
            msg = f"invalid video id {video_id!r}"
            raise BadParams(msg)
        return self._dir / f"{video_id}.sponsor.json"

    def _stored(self, video_id: str) -> list[JsonDict] | None:
        try:
            data: list[JsonDict] | None = read_json(self.sidecar(video_id), None, list)
        except Internal:
            return None  # corrupt sidecar: refetch rather than fail playback
        return data

    def _fetch(self, video_id: str) -> list[JsonDict]:
        prefix = hashlib.sha256(video_id.encode()).hexdigest()[:4]
        params = {"categories": _compact(CATEGORIES), "actionTypes": _compact(ACTION_TYPES)}
        try:
            body = self._get(API.format(prefix), params)
        except NetworkError as exc:
            if exc.status == HTTP_NOT_FOUND:
                return []
            raise
        return parse_answer(body, video_id)

    def segments(self, video_id: str) -> list[JsonDict]:
        """Segments for `video_id` (NetworkError when none known and offline)."""
        side = self.sidecar(video_id)
        with self._lock:
            cached = self._cache.get(video_id)
        if cached is not None:
            return cached
        found = self._stored(video_id)
        if found is None:
            found = self._fetch(video_id)
            if (self._dir / f"{video_id}.m4a").is_file():
                write_json(side, found)
        with self._lock:
            self._cache[video_id] = found
        return found

    def save_sidecar(self, video_id: str) -> None:
        """Store the segments next to a finished download (may raise NetworkError)."""
        write_json(self.sidecar(video_id), self.segments(video_id))

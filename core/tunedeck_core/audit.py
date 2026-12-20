"""`audit_downloads` (rule 7): old YouTube downloads get the original track and title.

Synchronous like `ytdlp_update`: the Android host runs every call on its own
worker thread (CoreHost.executor), so a long pass blocks only this call.
Sequential, one track at a time. InnerTube (~0.3 s) is asked first; yt-dlp
(~20 s on a phone) only for multi-track videos or an InnerTube miss. A rate
limit puts InnerTube into its 5-minute cooldown, and every track after that
fails at once without a request (no yt-dlp, no oEmbed); the next pass resumes.
"""

from __future__ import annotations

import contextlib
import shutil
import tempfile
import threading
from collections.abc import Mapping
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

from tunedeck_core import audiotrack as at
from tunedeck_core import handlers, original_title, shrink, tagging
from tunedeck_core import params as p
from tunedeck_core.core import Core
from tunedeck_core.errors import CoreError, ExtractFailed
from tunedeck_core.innertube import FastPathMiss, RateLimited
from tunedeck_core.innertube_parse import BOT_MARKERS

JsonDict = dict[str, Any]
COUNTS = ("checked", "redownloaded", "retagged", "flagged")
# `once`: the first launch after the no-AI-dub update audits, later ones skip.
MARKER = "audit_v1.done"
COOLING = "rate limited: innertube is cooling down"
_RUNNING = threading.Lock()


def _record(core: Core, track: JsonDict, fields: Mapping[str, Any]) -> JsonDict:
    updated = {**track, **fields}
    core.downloads.update(updated)
    return updated


def _stored_multi(track: JsonDict) -> bool:
    """Return whether a recorded acont/track id proves a multi-track video."""
    return track.get("acont") is not None or track.get("audio_track_id") is not None


def _single(offered: list[Any]) -> bool:
    return not any(o["acont"] or o["track_id"] for o in offered)


def _innertube_single(core: Core, video_id: str) -> JsonDict | None:
    """Return the chosen track summary when InnerTube shows a single-track video, else None."""
    try:
        event = core.innertube.extract(video_id)[at.AUDIO_TRACK]
    except FastPathMiss:  # includes OnlyAiDub: a tagged dub means multi-track
        return None
    chosen: JsonDict | None = event["chosen"]
    return chosen if chosen is not None and _single(event["offered"]) else None


def _redownload(core: Core, track: JsonDict) -> JsonDict:
    """Fetch the chosen track beside the state, then swap it in at the stored path.

    The scratch dir is outside downloads_dir (downloads_list would list it);
    `.audit` is no audio suffix, so a crash mid-copy leaves nothing listed.
    """
    old = Path(str(track["path"]))
    staged = old.with_name(old.name + ".audit")
    core.config.state_dir.mkdir(parents=True, exist_ok=True)
    scratch = Path(tempfile.mkdtemp(prefix="audit-", dir=core.config.state_dir))
    try:
        fresh = handlers.fetch_youtube(core, str(track["video_id"]), scratch, lambda _f: None)
        shutil.move(fresh["path"], staged)  # a rename unless state/downloads are two filesystems
        staged.replace(old)
    finally:
        shutil.rmtree(scratch, ignore_errors=True)
        staged.unlink(missing_ok=True)
    # A fresh file: the old one's shrink record (shrink.py) no longer applies.
    fresh |= {"path": str(old), "shrunk_from": None, "shrink_error": None}
    return _record(core, track, fresh)


def _audio(core: Core, track: JsonDict) -> tuple[str, JsonDict]:
    """(outcome, updated track); raises CoreError (RateLimited included) on failure."""
    if track.get("acont") == at.ORIGINAL:
        return "ok", track
    video_id = str(track["video_id"])
    chosen = _innertube_single(core, video_id)
    if chosen is not None and not _stored_multi(track):
        fields = {"itag": chosen["itag"], "audio_track_id": None, "acont": chosen["acont"]}
        return "ok", _record(
            core, track, fields | {"filesize": chosen["filesize"], "ai_dub": False}
        )
    with core.ytdlp_lock.shared():
        choice = core.runtime().probe(video_id)
    if choice is None:
        msg = f"yt-dlp listed no formats for {video_id}"
        raise ExtractFailed(msg)
    # A shrunk file is compared by the size it had before (shrink.py records it).
    size = track.get("shrunk_from") or tagging.untagged_size(Path(str(track["path"])))
    if choice.ai_dub:  # nothing better exists: a re-download could only fetch the same dub
        if size is None or size != choice.track.filesize:
            return "unknown", track  # not provably that dub: flag nothing, record nothing
        core.latency(event="audio_track", video_id=video_id, path="audit", **choice.event())
        return "flagged", _record(core, track, choice.local_fields())
    offered = [t.summary() for t in choice.offered]
    if (_single(offered) and not _stored_multi(track)) or size == choice.track.filesize:
        return "ok", _record(core, track, choice.local_fields())
    return "redownloaded", _redownload(core, track)


def _retagged(core: Core, track: JsonDict) -> bool:
    with contextlib.suppress(CoreError):  # an untaggable file keeps its title
        return original_title.retag(core, track) is not None
    return False


def _blocked(exc: Exception) -> bool:
    """InnerTube's rate limit, or yt-dlp answering a bot check / HTTP 429."""
    text = str(exc).lower()
    return isinstance(exc, RateLimited) or "429" in text or any(m in text for m in BOT_MARKERS)


@dataclass
class _Pass:
    """One audit pass: the counts, and why it stopped sending requests (if it did)."""

    core: Core
    counts: dict[str, int] = field(default_factory=lambda: dict.fromkeys(COUNTS, 0))
    stop: str | None = None

    def check(self, track: JsonDict) -> None:
        """Audit one track; a rate limit makes it and every later track fail unasked."""
        core, video_id = self.core, str(track["video_id"])
        self.counts["checked"] += 1
        self.stop = self.stop or (COOLING if core.innertube.cooling_down() else None)
        if self.stop is not None:
            self._log(video_id, "failed", self.stop)
            return
        error: str | None = None
        try:
            outcome, track = _audio(core, track)
        except (CoreError, OSError) as exc:  # OSError: disk full while swapping the file in
            if _blocked(exc):
                self.stop = str(exc)
                self._log(video_id, "failed", self.stop)
                return
            outcome, error = "failed", f"{getattr(exc, 'code', 'internal')}: {exc}"
        if outcome in self.counts:
            self.counts[outcome] += 1
        if _retagged(core, track):
            self.counts["retagged"] += 1
        self._log(video_id, outcome, error)

    def _log(self, video_id: str, outcome: str, error: str | None) -> None:
        extra = {"error": error} if error else {}
        self.core.latency(event="audit", video_id=video_id, outcome=outcome, **extra)


def audit_downloads(core: Core, params: p.Params) -> JsonDict:
    """Check every YouTube download; `once` = skip when a full pass already finished."""
    # A launch-time `once` pass and the Settings button must not swap the same files.
    with _RUNNING:
        marker = core.config.state_dir / MARKER
        if p.opt_bool(params, "once") and marker.is_file():
            return {"skipped": True, **dict.fromkeys(COUNTS, 0)}
        audit = _Pass(core)
        for track in core.downloads.local_tracks():
            if track["source"] == "youtube" and track.get("video_id"):
                audit.check(track)
        if audit.counts["redownloaded"] or audit.counts["retagged"]:
            core.deps.files_changed()  # stale Music/tunedeck/ copies get re-exported
        if audit.counts["redownloaded"]:
            shrink.kick(core)  # a fresh copy may be over the limit again
        if audit.stop is None:  # a rate-limited pass runs again on the next `once` call
            marker.parent.mkdir(parents=True, exist_ok=True)
            marker.touch()
        return {"skipped": False, **audit.counts}

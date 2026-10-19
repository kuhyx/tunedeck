"""Async download jobs (DownloadJob) and the index of finished files (LocalTrack)."""

from __future__ import annotations

import threading
import uuid
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path
from typing import Any

from tunedeck_core.audiotrack import LOCAL_FIELDS
from tunedeck_core.errors import CoreError, NotFound
from tunedeck_core.jsonfile import read_json, write_json
from tunedeck_core.tagging import read_any

JsonDict = dict[str, Any]
Progress = Callable[[float], None]
Runner = Callable[[Progress], JsonDict]
Spawn = Callable[[Callable[[], None]], None]
LOCAL_EXTS = {".m4a", ".mp3", ".opus", ".ogg", ".flac", ".wav"}


def _keyed(track: JsonDict) -> JsonDict:
    """Index entries from before video_id/guid existed: yt-dlp names files `<id>.m4a`.

    Entries from before the track fields existed read them as null (not recorded).
    """
    youtube = track.get("source") == "youtube"
    stem = Path(str(track["path"])).stem if youtube else None
    return {"video_id": stem, "guid": None} | dict.fromkeys(LOCAL_FIELDS) | track


def spawn_thread(fn: Callable[[], None]) -> None:
    """Default executor: one daemon thread per job (downloads are I/O-bound)."""
    threading.Thread(target=fn, name="tunedeck-download", daemon=True).start()


@dataclass
class _Job:
    job_id: str
    state: str = "queued"
    progress: float = 0.0
    path: str | None = None
    error: str | None = None

    def snapshot(self) -> JsonDict:
        return {
            "job_id": self.job_id,
            "state": self.state,
            "progress": self.progress,
            "path": self.path,
            "error": self.error,
        }


class DownloadManager:
    """Runs jobs via `spawn`; finished LocalTracks are appended to downloads.json."""

    def __init__(self, state_dir: Path, downloads_dir: Path, spawn: Spawn) -> None:
        """Index lives in `state_dir`; `spawn` decides where runners execute."""
        self._index = state_dir / "downloads.json"
        self._dir = downloads_dir
        self._spawn = spawn
        self._jobs: dict[str, _Job] = {}
        self._lock = threading.Lock()

    def start(self, runner: Runner) -> JsonDict:
        """Queue `runner`; returns the job as it was when queued."""
        job = _Job(job_id=uuid.uuid4().hex)
        with self._lock:
            self._jobs[job.job_id] = job
            queued = job.snapshot()
        self._spawn(lambda: self._run(job, runner))
        return queued

    def _progress(self, job: _Job) -> Progress:
        def report(fraction: float) -> None:
            with self._lock:
                job.progress = round(max(job.progress, min(fraction, 1.0)), 4)

        return report

    def _run(self, job: _Job, runner: Runner) -> None:
        with self._lock:
            job.state = "running"
        try:
            track = runner(self._progress(job))
        except CoreError as exc:
            self._fail(job, f"{exc.code}: {exc}")
            return
        except Exception as exc:  # noqa: BLE001 - a job must always end in a state
            self._fail(job, f"internal: {type(exc).__name__}: {exc}")
            return
        with self._lock:
            self._remember(track)
            job.state, job.progress, job.path = "done", 1.0, track["path"]

    def _fail(self, job: _Job, message: str) -> None:
        with self._lock:
            job.state, job.error = "failed", message

    def _remember(self, track: JsonDict) -> None:
        items = [t for t in self._load() if t.get("path") != track["path"]]
        items.append(track)
        write_json(self._index, items)

    def update(self, track: JsonDict) -> None:
        """Replace the index entry with `track`'s path in place (no entry: no-op)."""
        with self._lock:
            items = [track if t.get("path") == track["path"] else t for t in self._load()]
            write_json(self._index, items)

    def _load(self) -> list[JsonDict]:
        data: list[JsonDict] = read_json(self._index, [], list)
        return data

    def status(self, job_id: str) -> JsonDict:
        """Return the DownloadJob for `job_id` (jobs live for the process lifetime)."""
        with self._lock:
            job = self._jobs.get(job_id)
            if job is None:
                msg = f"no download job {job_id}"
                raise NotFound(msg)
            return job.snapshot()

    def local_tracks(self) -> list[JsonDict]:
        """Indexed downloads still on disk, then every other audio file (source "local")."""
        ours = [_keyed(t) for t in self._load() if Path(str(t.get("path"))).is_file()]
        known = {Path(str(t["path"])).resolve() for t in ours}
        found = sorted(self._dir.rglob("*")) if self._dir.is_dir() else []
        foreign = [
            {"path": str(f), **read_any(f), "source": "local", "video_id": None, "guid": None}
            | dict.fromkeys(LOCAL_FIELDS)
            for f in found
            if f.suffix.lower() in LOCAL_EXTS and f.is_file() and f.resolve() not in known
        ]
        return ours + foreign

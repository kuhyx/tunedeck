"""Async download jobs (DownloadJob) and the index of finished files (LocalTrack)."""

from __future__ import annotations

import threading
import time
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
# Read from disk on every list, never stored in downloads.json.
_COMPUTED = ("size_bytes",)


def _keyed(track: JsonDict) -> JsonDict:
    """Index entries from before video_id/guid existed: yt-dlp names files `<id>.m4a`.

    Entries from before the track fields existed read them as null (not recorded).
    """
    youtube = track.get("source") == "youtube"
    stem = Path(str(track["path"])).stem if youtube else None
    return {"video_id": stem, "guid": None} | dict.fromkeys(LOCAL_FIELDS) | track


def _disk(path: Path) -> JsonDict:
    """Return a foreign file's date (its mtime) and size."""
    st = path.stat()
    return {"added_at": int(st.st_mtime), "size_bytes": st.st_size}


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

    def __init__(
        self,
        state_dir: Path,
        downloads_dir: Path,
        spawn: Spawn,
        clock: Callable[[], float] = time.time,
    ) -> None:
        """Index lives in `state_dir`; `spawn` decides where runners execute."""
        self._index = state_dir / "downloads.json"
        self._dir = downloads_dir
        self._spawn = spawn
        self._clock = clock
        self._jobs: dict[str, _Job] = {}
        self._lock = threading.Lock()

    def start(self, runner: Runner, after: Callable[[], object] | None = None) -> JsonDict:
        """Queue `runner`; returns the job as it was when queued.

        `after` runs once a finished track is in the index (not after a failure).
        """
        job = _Job(job_id=uuid.uuid4().hex)
        with self._lock:
            self._jobs[job.job_id] = job
            queued = job.snapshot()
        self._spawn(lambda: self._run(job, runner, after))
        return queued

    def _progress(self, job: _Job) -> Progress:
        def report(fraction: float) -> None:
            with self._lock:
                job.progress = round(max(job.progress, min(fraction, 1.0)), 4)

        return report

    def _run(self, job: _Job, runner: Runner, after: Callable[[], object] | None) -> None:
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
        if after is not None:
            after()

    def _fail(self, job: _Job, message: str) -> None:
        with self._lock:
            job.state, job.error = "failed", message

    def _remember(self, track: JsonDict) -> None:
        items = [t for t in self._load() if t.get("path") != track["path"]]
        items.append({"added_at": int(self._clock())} | track)
        write_json(self._index, items)

    def update(self, track: JsonDict) -> None:
        """Replace the index entry with `track`'s path in place (no entry: no-op).

        The download date survives (an audit swap is not a new download) and
        the on-disk size, re-read on every list, is not stored.
        """
        self.replace(str(track["path"]), track)

    def replace(self, old_path: str, track: JsonDict) -> bool:
        """Swap the entry at `old_path` for `track` (its path may differ); False when gone.

        Like update: the download date survives and the on-disk size is not stored.
        """
        stored = {k: v for k, v in track.items() if k not in _COMPUTED}
        with self._lock:
            items = self._load()
            found = any(t.get("path") == old_path for t in items)
            items = [
                {"added_at": t.get("added_at")} | stored if t.get("path") == old_path else t
                for t in items
            ]
            write_json(self._index, items)
            return found

    def entries(self) -> list[JsonDict]:
        """Return the raw index (downloads.json), files on disk or not."""
        with self._lock:
            return self._load()

    def forget(self, paths: set[str]) -> None:
        """Drop the index entries of `paths` (the files are the caller's)."""
        with self._lock:
            write_json(self._index, [t for t in self._load() if t.get("path") not in paths])

    def _backfilled(self) -> list[JsonDict]:
        """Return the index; entries from before `added_at` get the file mtime (stored once).

        Persisted rather than derived on every list: an audit swap rewrites the
        file in place and would move the date.
        """
        with self._lock:
            items = self._load()
            stale = False
            for t in items:
                path = Path(str(t.get("path")))
                if t.get("added_at") is None and path.is_file():
                    t["added_at"] = int(path.stat().st_mtime)
                    stale = True
            if stale:
                write_json(self._index, items)
            return items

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
        ours = [
            _keyed(t) | {"size_bytes": Path(str(t["path"])).stat().st_size}
            for t in self._backfilled()
            if Path(str(t.get("path"))).is_file()
        ]
        known = {Path(str(t["path"])).resolve() for t in ours}
        found = sorted(self._dir.rglob("*")) if self._dir.is_dir() else []
        foreign = [
            {"path": str(f), **read_any(f), "source": "local", "video_id": None, "guid": None}
            | dict.fromkeys(LOCAL_FIELDS)
            | _disk(f)
            for f in found
            if f.suffix.lower() in LOCAL_EXTS and f.is_file() and f.resolve() not in known
        ]
        return ours + foreign

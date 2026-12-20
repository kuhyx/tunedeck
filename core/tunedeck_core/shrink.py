"""Keep every download under 10 MB: the host re-encodes bigger ones to Opus in an .m4a.

One background pass at a time (`kick`), WORKERS files at a time (one encode
keeps ~1.5 cores busy, the phone has 8): first the files
that can get under the limit, biggest first, then the ones too long to (a
10 h lecture takes ~45 min of CPU and must not hold up the rest). A download
finishing or `downloads_shrink` (every launch) kicks it. The bitrate is what
fits the file's duration into TARGET_BYTES (minus its tags),
so a 2.4 h podcast gets ~8.9 kbps mono speech and a 15 min song 48+ kbps.
Opus cannot go below MIN_BPS: audio past ~3.5 h stays above the limit, still
~20x smaller than the 128 kbps original.

The new file is swapped in atomically only when the original is unchanged and
still indexed; the entry keeps its date and records `shrunk_from` (the
original's size without its tag box, for audit_downloads). An .mp3/.ogg
download becomes `<stem>.m4a` (its old shared copy is deleted). A failure is
recorded as `shrink_error` and that file is not tried again.

With `encoder_url` set (settings), each encode goes to the PC first
(remote_shrink.py: resumable upload, encode, fetch); an unreachable PC, one
that stops answering for 2 min, or a PC-side failure falls back to the phone.
"""

from __future__ import annotations

import contextlib
import os
import time
from collections.abc import Collection
from dataclasses import dataclass
from pathlib import Path
from typing import Any

from tunedeck_core import params as p
from tunedeck_core import remote_shrink, tagging
from tunedeck_core.core import Core
from tunedeck_core.errors import CoreError

JsonDict = dict[str, Any]
LIMIT_BYTES = 10_000_000
# The limit minus room for the MP4 index boxes (and a little for rounding).
TARGET_BYTES = 9_700_000
MIN_BPS = 6_000
MAX_BPS = 96_000
STEREO_BPS = 40_000
# Opus' own bands: wideband speech below SWB_BPS, super-wideband below FULLBAND_BPS.
SWB_BPS = 12_000
FULLBAND_BPS = 24_000
# 400 bps = one byte per 20 ms Opus frame: CBR frames all share one size, so
# the sample-size table stays a single number instead of 4 bytes per frame.
BPS_STEP = 400
# Longer audio stays over the limit even at MIN_BPS: it waits for the rest.
FIT_MAX_S = TARGET_BYTES * 8 // MIN_BPS
TEMP_SUFFIX = ".shrink"
# Files encoded side by side: half the cores, so playback and the UI keep the rest.
WORKERS = max(1, min(4, (os.cpu_count() or 2) // 2))


@dataclass(frozen=True)
class Plan:
    """What the host encoder is asked for."""

    bitrate: int
    sample_rate: int
    channels: int


def plan(duration_s: float, tag_bytes: int) -> Plan:
    """Bitrate that fits `duration_s` of audio plus its tags into TARGET_BYTES."""
    fit = int((TARGET_BYTES - tag_bytes) * 8 / max(duration_s, 1.0))
    bitrate = max(MIN_BPS, min(MAX_BPS, fit // BPS_STEP * BPS_STEP))
    rate = 48_000 if bitrate >= FULLBAND_BPS else 24_000 if bitrate >= SWB_BPS else 16_000
    return Plan(bitrate, rate, 2 if bitrate >= STEREO_BPS else 1)


def kick(core: Core) -> bool:
    """Start the background pass; False when the host cannot shrink or one is running."""
    if core.deps.shrink is None:
        return False
    state = core.shrinking
    with state.lock:
        if state.running:
            state.again = True  # the running pass re-scans before it stops
            return False
        state.running = WORKERS
    lengths: dict[str, float | None] = {}
    for _ in range(WORKERS):
        core.deps.lookup_spawn(lambda: _work(core, lengths))
    return True


def rank(size: int, duration_s: float | None) -> tuple[bool, int]:
    """Sort key, highest first: can it fit under the limit, then its size."""
    return (duration_s is None or duration_s <= FIT_MAX_S, size)


def _next(
    core: Core, lengths: dict[str, float | None], claimed: Collection[str] = ()
) -> JsonDict | None:
    """Pick the top-`rank` download over the limit that was never shrunk or failed.

    `lengths` caches each path's duration for the pass (one header read each);
    paths in `claimed` are being encoded by another worker.
    """
    best: tuple[tuple[bool, int], JsonDict] | None = None
    for entry in core.downloads.entries():
        if entry.get("shrunk_from") is not None or entry.get("shrink_error"):
            continue
        if str(entry.get("path")) in claimed:
            continue
        path = Path(str(entry.get("path")))
        size = path.stat().st_size if path.is_file() else 0
        if size <= LIMIT_BYTES:
            continue
        if str(path) not in lengths:
            lengths[str(path)] = tagging.length_s(path) or entry.get("duration_s")
        key = rank(size, lengths[str(path)])
        if best is None or key > best[0]:
            best = (key, entry)
    return best[1] if best else None


def _claim(core: Core, lengths: dict[str, float | None]) -> JsonDict | None:
    """Take the next file for this worker into `claimed`; None stops the worker."""
    state = core.shrinking
    while True:
        with state.lock:
            entry = _next(core, lengths, state.claimed)
            if entry is not None:
                state.claimed.add(str(entry["path"]))
                return entry
            if not state.again:
                return None
            state.again = False  # kicked mid-pass: scan once more


def _work(core: Core, lengths: dict[str, float | None]) -> None:
    state = core.shrinking
    try:
        while (entry := _claim(core, lengths)) is not None:
            try:
                shrink_one(core, entry)
            finally:
                with state.lock:
                    state.claimed.discard(str(entry["path"]))
    finally:
        with state.lock:
            state.running -= 1
            if not state.running:
                state.again = False


def _target(src: Path) -> Path:
    """`<stem>.m4a` beside `src` (an .m4a keeps its own path)."""
    if src.suffix.lower() == ".m4a":
        return src
    final = src.with_suffix(".m4a")
    return final if not final.exists() else src.with_name(f"{src.stem}-opus.m4a")


def _remote(core: Core) -> remote_shrink.Remote | None:
    settings = core.settings.get()
    url = str(settings.get("encoder_url") or "")
    return remote_shrink.Remote(url, str(settings.get("encoder_token") or "")) if url else None


def _run_encoder(core: Core, src: Path, temp: Path, chosen: Plan) -> str:
    """Encode `src` into `temp` on the PC when it answers, else here; return where."""
    args = (chosen.bitrate, chosen.sample_rate, chosen.channels)
    if (remote := _remote(core)) is not None:
        core.deps.shrink_hold(True)  # noqa: FBT003 - the hook's one flag
        try:
            if remote_shrink.encode(remote, src, temp, args):
                return "pc"
        finally:
            core.deps.shrink_hold(False)  # noqa: FBT003
    hook = core.deps.shrink
    assert hook is not None  # noqa: S101 - kick only starts a pass when the host has one
    if not hook(str(src), str(temp), *args):
        msg = "the host encoder failed"
        raise RuntimeError(msg)
    return "phone"


def _encode(core: Core, entry: JsonDict, src: Path, temp: Path) -> tuple[int, Plan, str]:
    """Encode + tag `src` into `temp`: (its untagged size, plan, where). RuntimeError: failed."""
    duration = tagging.length_s(src) or entry.get("duration_s")
    if not duration:
        msg = "unknown duration"
        raise RuntimeError(msg)
    untagged = tagging.untagged_size(src)
    size = src.stat().st_size
    chosen = plan(float(duration), size - untagged if untagged is not None else 0)
    where = _run_encoder(core, src, temp, chosen)
    fallback = tagging.Tags(
        str(entry.get("title") or src.stem), entry.get("artist"), entry.get("album"), None
    )
    tagging.copy_tags(src, temp, fallback)
    length = tagging.length_s(temp) or 0.0
    if abs(length - float(duration)) > max(5.0, 0.02 * float(duration)):
        msg = f"encoded {length:.0f} s of {float(duration):.0f} s"
        raise RuntimeError(msg)
    if temp.stat().st_size >= size:
        msg = "the encoded file is not smaller"
        raise RuntimeError(msg)
    return (untagged if untagged is not None else size), chosen, where


def shrink_one(core: Core, entry: JsonDict) -> bool:
    """Shrink one indexed download; True when the smaller file is in place."""
    src = Path(str(entry["path"]))
    temp = src.with_name(src.name + TEMP_SUFFIX)
    started, before = time.monotonic(), src.stat()
    record: dict[str, Any] = {"event": "shrink", "file": src.name, "from_bytes": before.st_size}
    try:
        original, chosen, where = _encode(core, entry, src, temp)
        record |= {"bitrate": chosen.bitrate, "to_bytes": temp.stat().st_size, "on": where}
        now = src.stat()
        if (now.st_size, now.st_mtime_ns) != (before.st_size, before.st_mtime_ns):
            record["outcome"] = "changed"  # swapped or retagged meanwhile: next pass
            return False
        final = _target(src)
        fields = {"path": str(final), "shrunk_from": original, "shrink_error": None}
        if not core.downloads.replace(str(src), {**entry, **fields}):
            record["outcome"] = "deleted"
            return False
        temp.replace(final)
        if final != src:
            src.unlink(missing_ok=True)
            with contextlib.suppress(Exception):  # best effort, like delete_local's
                core.deps.delete_exports([str(src)])
        record["outcome"] = "ok"
    except (RuntimeError, CoreError, OSError) as exc:
        record |= {"outcome": "failed", "error": f"{type(exc).__name__}: {exc}"}
        core.downloads.replace(str(src), {**entry, "shrink_error": record["error"]})
        return False
    finally:
        temp.unlink(missing_ok=True)
        temp.with_name(temp.name + ".mdat").unlink(missing_ok=True)  # the host's scratch
        temp.with_name(temp.name + ".part").unlink(missing_ok=True)  # a cut PC fetch
        core.latency(**record, ms=int((time.monotonic() - started) * 1000))
    core.deps.files_changed()
    return True


def downloads_shrink(core: Core, _params: p.Params) -> JsonDict:
    """Start the background pass (every launch); answers at once."""
    return {"started": kick(core)}

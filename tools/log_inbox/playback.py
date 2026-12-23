"""Find songs YouTube still refuses to serve in the phone's uploaded logs.

The core checks a stream URL before it plays it and asks again as a new
visitor when the answer is HTTP 403. Only when that did not help does its
``extract`` latency event say ``answers HTTP 403``; the song then waits 13-38 s
for yt-dlp, which looks like a skipped song. Older app versions never write
that text, so every hit is from a version that has the check.
"""

from __future__ import annotations

import json
import re
from collections.abc import Iterator
from pathlib import Path

from filing import MARK, REPO, iso

REFUSED = "answers HTTP 403"
ERROR = "YouTube refuses the stream URLs (Forbidden), also as a new visitor; songs wait for yt-dlp"
_EVENT = re.compile(r"^(?P<day>\d\d-\d\d) \S+ +(?P<pid>\d+) .*tunedeck\.latency: (?P<json>\{.*\})$")


def _refusals(log: Path) -> Iterator[tuple[str, float]]:
    """Yield (process, epoch seconds) of each refused extraction in ``log``."""
    try:
        text = log.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return
    for line in text.splitlines():
        if REFUSED not in line or not (match := _EVENT.match(line)):
            continue
        try:
            event = json.loads(match["json"])
            at = float(event["t"]) / 1000
        except ValueError, KeyError, TypeError:
            continue  # cut off by the upload; the next scan reads it again
        if event.get("event") == "extract":
            yield f"{log.parent.parent.name}/{match['day']}/{match['pid']}", at


def refused_processes(logs: Path) -> dict[str, float]:
    """Map each app process (``device/MM-DD/pid``) with refused songs to the first one's time.

    A process uploads its log several times and every upload repeats the
    earlier lines, so the process is what counts, not the line.
    """
    first: dict[str, float] = {}
    for log in logs.glob("*/*/*.log"):
        for process, at in _refusals(log):
            first[process] = min(at, first.get(process, at))
    return first


def entry(at: float) -> dict[str, object]:
    """Return the app-errors spool entry for one process (one shared signature)."""
    return {
        "at": iso(at),
        "build": 0,  # the logs do not state the app version
        "error": ERROR,
        "kind": "ui.error",
        "mark": MARK,
        "repo": REPO,
        "route": "extract_audio",
        "stack": [],
    }

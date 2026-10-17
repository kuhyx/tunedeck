"""Latency records: dicts handed to a host-provided sink (logcat + capped file on Android)."""

from __future__ import annotations

import contextlib
from collections.abc import Callable
from typing import Any

LatencySink = Callable[[dict[str, Any]], None]


def emit(sink: LatencySink | None, **fields: Any) -> None:
    """Send one record to `sink`; a missing or failing sink never affects playback."""
    if sink is None:
        return
    with contextlib.suppress(Exception):
        sink({"side": "core", **fields})

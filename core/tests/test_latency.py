"""The latency hook never takes playback down."""

from __future__ import annotations

from typing import Any

from tunedeck_core.latency import emit


def test_emit_tags_core_and_swallows_sink_errors() -> None:
    seen: list[dict[str, Any]] = []
    emit(seen.append, event="x", ms=3)
    assert seen == [{"side": "core", "event": "x", "ms": 3}]
    emit(None, event="x")

    def boom(_rec: dict[str, Any]) -> None:
        raise RuntimeError

    emit(boom, event="x")

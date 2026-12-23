"""Tests for the refused-stream check over the phone's uploaded logs."""

import json
from pathlib import Path

from inbox_support import entries, scan

import log_inbox

T = 1_798_060_174_694


def event(
    pid: int = 4742, t: int = T, error: str = "answers HTTP 403", kind: str = "extract"
) -> str:
    fields = {
        "t": t,
        "side": "core",
        "event": kind,
        "video_id": "cjqrX3Ibbpk",
        "path": "innertube",
        "mode": "auto",
        "ms": 533,
        "error": f"innertube android_vr: stream URL for cjqrX3Ibbpk {error}",
    }
    return f"12-23 22:09:34.694 {pid:5}  4815 I tunedeck.latency: {json.dumps(fields)}"


def upload(tmp: Path, name: str, *lines: str) -> None:
    day = tmp / "logs" / "logs" / "dev1" / "2026-12-23"
    day.mkdir(parents=True, exist_ok=True)
    (day / name).write_text("\n".join(["2026-12-23T21:09:29.351349Z I app: started", "", *lines]))


def test_refused_streams_spool_one_entry_per_process(tmp_path: Path) -> None:
    upload(tmp_path, "1.log", event(t=T + 5000), event())
    upload(tmp_path, "2.log", event(), event(t=T + 5000), event(t=T + 9000))
    scan(tmp_path)
    scan(tmp_path)
    [first] = entries(tmp_path)
    assert first["at"] == "2026-12-23T21:09:34Z"
    assert first["route"] == "extract_audio"
    assert "Forbidden" in first["error"]
    upload(tmp_path, "3.log", event(pid=5100, t=T + 60_000))
    scan(tmp_path)
    assert [e["error"] for e in entries(tmp_path)] == [first["error"]] * 2


def test_other_errors_and_old_versions_are_ignored(tmp_path: Path) -> None:
    upload(
        tmp_path,
        "1.log",
        "12-23 19:14:27.981  7250  7250 E AudioPlayer: TYPE_SOURCE: Response code: 403",
        event(error="UNPLAYABLE This video is not available"),
        event(kind="play_failed"),
        event()[:-20],
        event()[:-20] + "}",
        event().replace(f'"t": {T}, ', ""),
    )
    scan(tmp_path)
    assert entries(tmp_path) == []


def test_failed_spool_write_is_retried(tmp_path: Path) -> None:
    upload(tmp_path, "1.log", event())
    (tmp_path / "xdg").write_text("a file where the state dir should be")
    scan(tmp_path)
    (tmp_path / "xdg").unlink()
    scan(tmp_path)
    assert len(entries(tmp_path)) == 1


def test_state_of_pruned_logs_is_dropped(tmp_path: Path) -> None:
    upload(tmp_path, "1.log", event())
    scan(tmp_path)
    state = tmp_path / "state.json"
    assert list(json.loads(state.read_text())["refused"]) == ["dev1/12-23/4742"]
    log_inbox.prune(tmp_path / "logs", now=4e9)
    scan(tmp_path)
    assert json.loads(state.read_text())["refused"] == {}

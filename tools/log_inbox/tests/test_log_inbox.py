"""Tests for the PC side of tunedeck's log upload: notify + prune, no Claude."""

import json
import os
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import log_inbox

NOW = 1_800_000_000.0

REPORT = """---
kind: tunedeck-error-report
signature: {sig}
created: 2026-10-24T08:00:00Z
app_version: 0.1.0+1
git_sha: abc1234
device: dev1
---
# tunedeck error report

BackendException(network): HTTPSConnectionPool [Errno 13] Permission denied
more lines
"""


def _report(root: Path, name: str, sig: str, age: float = 60) -> Path:
    errors = root / "errors"
    errors.mkdir(parents=True, exist_ok=True)
    path = errors / name
    path.write_text(REPORT.format(sig=sig))
    os.utime(path, (NOW - age, NOW - age))
    return path


def _scan(root: Path, state: Path) -> list[tuple[str, str]]:
    sent: list[tuple[str, str]] = []
    log_inbox.scan(root, state, now=NOW, notify=lambda t, b: sent.append((t, b)))
    return sent


def test_new_report_notifies_with_error_line_and_path(tmp_path: Path) -> None:
    path = _report(tmp_path, "dev1_20261024T080000Z_aaaaaaaaaaaa.md", "aaaaaaaaaaaa")
    sent = _scan(tmp_path, tmp_path / "state.json")
    assert len(sent) == 1
    title, body = sent[0]
    assert "aaaaaaaaaaaa" in title
    assert "Errno 13" in body
    assert str(path) in body


def test_latest_link_points_at_newest_report(tmp_path: Path) -> None:
    _report(tmp_path, "dev1_20261024T070000Z_aaaaaaaaaaaa.md", "aaaaaaaaaaaa", age=120)
    newest = _report(tmp_path, "dev1_20261024T080000Z_bbbbbbbbbbbb.md", "bbbbbbbbbbbb")
    _scan(tmp_path, tmp_path / "state.json")
    assert (tmp_path / "latest-error.md").resolve() == newest


def test_same_report_twice_notifies_once(tmp_path: Path) -> None:
    _report(tmp_path, "dev1_20261024T080000Z_aaaaaaaaaaaa.md", "aaaaaaaaaaaa")
    state = tmp_path / "state.json"
    assert len(_scan(tmp_path, state)) == 1
    assert _scan(tmp_path, state) == []


def test_repeat_signature_same_day_is_not_renotified(tmp_path: Path) -> None:
    state = tmp_path / "state.json"
    _report(tmp_path, "dev1_20261024T080000Z_aaaaaaaaaaaa.md", "aaaaaaaaaaaa")
    _scan(tmp_path, state)
    _report(tmp_path, "dev1_20261024T090000Z_aaaaaaaaaaaa.md", "aaaaaaaaaaaa")
    assert _scan(tmp_path, state) == []
    assert json.loads(state.read_text())["seen"]


def test_growing_and_foreign_files_are_skipped(tmp_path: Path) -> None:
    _report(tmp_path, "dev1_20261024T080000Z_aaaaaaaaaaaa.md", "aaaaaaaaaaaa", age=1)
    (tmp_path / "errors" / "notes.md").write_text("hello")
    os.utime(tmp_path / "errors" / "notes.md", (NOW - 60, NOW - 60))
    state = tmp_path / "state.json"
    assert _scan(tmp_path, state) == []
    # The growing one is picked up on a later pass, once it settled.
    os.utime(
        tmp_path / "errors" / "dev1_20261024T080000Z_aaaaaaaaaaaa.md",
        (NOW - 60, NOW - 60),
    )
    assert len(_scan(tmp_path, state)) == 1


def test_prune_drops_files_older_than_14_days(tmp_path: Path) -> None:
    old = tmp_path / "logs" / "dev1" / "2026-09-01" / "080000Z.log"
    new = tmp_path / "logs" / "dev1" / "2026-10-24" / "080000Z.log"
    for p, age_days in ((old, 15), (new, 1)):
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text("x")
        t = NOW - age_days * 86400
        os.utime(p, (t, t))
    old_err = _report(tmp_path, "dev1_20260901T080000Z_cccccccccccc.md", "cccccccccccc", 15 * 86400)
    log_inbox.prune(tmp_path, now=NOW)
    assert not old.exists()
    assert not old.parent.exists()
    assert new.exists()
    assert not old_err.exists()


def test_scan_without_errors_dir_is_quiet(tmp_path: Path) -> None:
    assert _scan(tmp_path, tmp_path / "state.json") == []
    assert time.time() > 0

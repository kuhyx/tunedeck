"""Tests for the PC side of tunedeck's log upload: app-errors spool + prune."""

import json
import os
from pathlib import Path

import pytest
from inbox_support import HEADLINE, NOW, SIG, entries, report, scan

import filing
import log_inbox


def test_new_report_spools_one_entry_and_copies(tmp_path: Path) -> None:
    name = f"dev1_20261024T080000Z_{SIG}.md"
    src = report(tmp_path / "logs", name)
    scan(tmp_path)
    copy = tmp_path / "repo" / ".error-reports" / name
    assert copy.read_text() == src.read_text()
    assert entries(tmp_path) == [
        {
            "at": "2026-10-24T08:00:00Z",
            "build": 11,
            "error": HEADLINE,
            "kind": "ui.error",
            "mark": "package:tunedeck",
            "repo": "kuhyx/tunedeck",
            "route": "BackendErrorView",
            "stack": [
                "#0      Foo.frame0 (package:tunedeck_backend/src/y.dart:10)",
                "#1      Foo.frame1 (package:tunedeck_backend/src/y.dart:11)",
                "#2      Foo.frame2 (package:tunedeck_backend/src/y.dart:12)",
            ],
            "version": "0.1.0",
        }
    ]
    assert list((tmp_path / "repo").glob("TODO*")) == []


def test_each_report_is_spooled_exactly_once(tmp_path: Path) -> None:
    report(tmp_path / "logs", f"dev1_20261024T080000Z_{SIG}.md")
    scan(tmp_path)
    scan(tmp_path)
    report(
        tmp_path / "logs",
        f"dev1_20261024T090000Z_{SIG}.md",
        created="2026-10-24T09:00:00Z",
    )
    scan(tmp_path)
    scan(tmp_path)
    assert [e["at"] for e in entries(tmp_path)] == [
        "2026-10-24T08:00:00Z",
        "2026-10-24T09:00:00Z",
    ]
    assert len(list((tmp_path / "repo" / ".error-reports").iterdir())) == 2


@pytest.mark.parametrize(
    ("where", "kind"),
    [
        ("flutter", "uncaught.flutter"),
        ("flutter: widgets library", "uncaught.flutter"),
        ("platform", "uncaught.platform"),
        ("player: history", "ui.error"),
    ],
)
def test_kind_follows_where(tmp_path: Path, where: str, kind: str) -> None:
    report(tmp_path / "logs", f"dev1_x_{SIG}.md", where=where)
    scan(tmp_path)
    [entry] = entries(tmp_path)
    assert entry["kind"] == kind
    assert entry["route"] == where


def test_unknown_version_and_bad_created_fall_back(tmp_path: Path) -> None:
    report(tmp_path / "logs", f"dev1_x_{SIG}.md", version="?", created="soon")
    scan(tmp_path)
    [entry] = entries(tmp_path)
    assert entry["build"] == 0
    assert "version" not in entry
    # The upload's mtime (NOW - 60) stands in for a missing creation time.
    assert entry["at"] == "2027-01-15T07:59:00Z"


def test_huge_stack_is_capped(tmp_path: Path) -> None:
    report(tmp_path / "logs", f"dev1_x_{SIG}.md", stack_lines=2000)
    scan(tmp_path)
    [entry] = entries(tmp_path)
    assert len(entry["stack"]) == filing.STACK_MAX
    assert all(f.startswith("#") for f in entry["stack"])


def test_spool_honours_xdg_state_home_else_home(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setenv("XDG_STATE_HOME", "/x/state")
    assert filing.spool_file() == Path("/x/state/app-errors-spool/tunedeck.jsonl")
    monkeypatch.delenv("XDG_STATE_HOME")
    monkeypatch.setenv("HOME", "/h")
    assert filing.spool_file() == Path("/h/.local/state/app-errors-spool/tunedeck.jsonl")


def test_already_seen_report_spools_nothing(tmp_path: Path) -> None:
    name = f"dev1_20261024T080000Z_{SIG}.md"
    report(tmp_path / "logs", name)
    (tmp_path / "state.json").write_text(json.dumps({"seen": {name: SIG}, "filed": {SIG: {}}}))
    scan(tmp_path)
    assert entries(tmp_path) == []


def test_missing_repo_still_spools(tmp_path: Path) -> None:
    report(tmp_path / "logs", f"dev1_20261024T080000Z_{SIG}.md")
    missing = tmp_path / "nope"
    log_inbox.scan(tmp_path / "logs", tmp_path / "state.json", now=NOW, repo=missing)
    assert not missing.exists()
    assert len(entries(tmp_path)) == 1


def test_failed_spool_write_is_retried(tmp_path: Path) -> None:
    report(tmp_path / "logs", f"dev1_20261024T080000Z_{SIG}.md")
    (tmp_path / "xdg").write_text("a file where the state dir should be")
    scan(tmp_path)
    (tmp_path / "xdg").unlink()
    scan(tmp_path)
    assert len(entries(tmp_path)) == 1


def test_no_notify_anywhere() -> None:
    for module in (log_inbox, filing):
        source = Path(module.__file__).read_text()
        assert "notify" not in source
        assert "subprocess" not in source


def test_latest_link_points_at_newestreport(tmp_path: Path) -> None:
    report(tmp_path / "logs", "dev1_20261024T070000Z_bbbbbbbbbbbb.md", "bbbbbbbbbbbb", age=120)
    newest = report(tmp_path / "logs", f"dev1_20261024T080000Z_{SIG}.md")
    scan(tmp_path)
    assert (tmp_path / "logs" / "latest-error.md").resolve() == newest


def test_growing_and_foreign_files_are_skipped(tmp_path: Path) -> None:
    name = f"dev1_20261024T080000Z_{SIG}.md"
    path = report(tmp_path / "logs", name, age=1)
    (tmp_path / "logs" / "errors" / "notes.md").write_text("hello")
    os.utime(tmp_path / "logs" / "errors" / "notes.md", (NOW - 60, NOW - 60))
    assert scan(tmp_path) == 1
    assert list((tmp_path / "repo").iterdir()) == []
    assert entries(tmp_path) == []
    # The growing one is picked up on a later pass, once it settled.
    os.utime(path, (NOW - 60, NOW - 60))
    assert scan(tmp_path) == 0
    assert len(entries(tmp_path)) == 1


def test_report_without_error_section_still_spools(tmp_path: Path) -> None:
    errors = tmp_path / "logs" / "errors"
    errors.mkdir(parents=True)
    path = errors / "drill_x_bbbbbbbbbbbb.md"
    path.write_text(
        "---\nkind: tunedeck-error-report\nsignature: bbbbbbbbbbbb\n"
        "created: 2026-10-24T00:00:00Z\n---\n# tunedeck error report (drill)\n"
        "DrillError: test of the spool path\n"
    )
    os.utime(path, (NOW - 60, NOW - 60))
    scan(tmp_path)
    [entry] = entries(tmp_path)
    assert entry["error"] == "DrillError: test of the spool path"
    assert entry["kind"] == "uncaught.flutter"
    assert entry["stack"] == []
    assert "route" not in entry


def test_prune_drops_old_logs_and_leaves_repo_copies(tmp_path: Path) -> None:
    root = tmp_path / "logs"
    old = root / "logs" / "dev1" / "2026-09-01" / "080000Z.log"
    new = root / "logs" / "dev1" / "2026-10-24" / "080000Z.log"
    for p, age_days in ((old, 15), (new, 1)):
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text("x")
        t = NOW - age_days * 86400
        os.utime(p, (t, t))
    old_err = report(root, f"dev1_20260901T080000Z_{SIG}.md", age=15 * 86400)
    scan(tmp_path)
    copy = tmp_path / "repo" / ".error-reports" / old_err.name
    os.utime(copy, (NOW - 30 * 86400, NOW - 30 * 86400))
    log_inbox.prune(root, now=NOW)
    assert not old.exists()
    assert not old.parent.exists()
    assert new.exists()
    assert not old_err.exists()
    assert copy.exists()


def test_scan_without_errors_dir_is_quiet(tmp_path: Path) -> None:
    assert scan(tmp_path) == 0
    assert list((tmp_path / "repo").iterdir()) == []
    assert entries(tmp_path) == []


def test_reporting_plumbing_frames_are_dropped(tmp_path: Path) -> None:
    path = report(tmp_path / "logs", f"dev1_x_{SIG}.md", stack_lines=0)
    plumbing = (
        "#0      reportBreak (package:tunedeck_backend/src/report_break.dart:22)\n"
        "#1      Diagnostics.reportError (package:tunedeck_backend/src/diag/diagnostics.dart:9)\n"
        "#2      _LikeState.tap (package:tunedeck_library/src/like_button.dart:49)"
    )
    path.write_text(path.read_text().replace("~~~text\n\n~~~", f"~~~text\n{plumbing}\n~~~"))
    os.utime(path, (NOW - 60, NOW - 60))
    scan(tmp_path)
    [entry] = entries(tmp_path)
    assert entry["stack"] == [
        "#2      _LikeState.tap (package:tunedeck_library/src/like_button.dart:49)"
    ]

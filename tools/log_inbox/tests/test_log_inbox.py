"""Tests for the PC side of tunedeck's log upload: TODO-fix files + prune."""

import json
import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import log_inbox

NOW = 1_800_000_000.0
SIG = "aaaaaaaaaaaa"
MAX_LINES = 250

# Mirrors the layout the app really uploads (see a report in errors/).
REPORT = """---
kind: tunedeck-error-report
signature: {sig}
created: {created}
app_version: 0.1.0+11
git_sha: abc1234
device: dev1
---
tunedeck error report — paste into Claude in ~/src/tunedeck to fix

**Classification:** Android blocked tunedeck's network. Tap Retry.

## Error
- where: BackendErrorView
- signature: {sig}

~~~text
BackendException(network): HTTPSConnectionPool [Errno 13] Permission denied
~~~

### Dart stack
~~~text
{stack}
~~~

## App
- version: 0.1.0+11

## logcat (900 lines)
~~~text
{logcat}
~~~
"""


def _report(  # noqa: PLR0913 -- test helper, keyword knobs
    root: Path,
    name: str,
    sig: str = SIG,
    *,
    age: float = 60,
    created: str = "2026-10-24T08:00:00Z",
    stack_lines: int = 3,
) -> Path:
    errors = root / "errors"
    errors.mkdir(parents=True, exist_ok=True)
    path = errors / name
    stack = "\n".join(f"#{i}      frame{i} (package:x/y.dart:{i})" for i in range(stack_lines))
    logcat = "\n".join(f"10-24 08:00:00 I tag: logcat line {i}" for i in range(900))
    path.write_text(REPORT.format(sig=sig, created=created, stack=stack, logcat=logcat))
    os.utime(path, (NOW - age, NOW - age))
    return path


def _scan(tmp: Path, repo: Path | None = None) -> int:
    repo = repo if repo is not None else tmp / "repo"
    repo.mkdir(exist_ok=True)
    return log_inbox.scan(tmp / "logs", tmp / "state.json", now=NOW, repo=repo)


def _todo(tmp: Path, sig: str = SIG) -> Path:
    return tmp / "repo" / f"TODO-fix-{sig}.md"


def test_new_report_files_todo_and_copy(tmp_path: Path) -> None:
    name = f"dev1_20261024T080000Z_{SIG}.md"
    src = _report(tmp_path / "logs", name)
    _scan(tmp_path)
    copy = tmp_path / "repo" / ".error-reports" / name
    assert copy.read_text() == src.read_text()
    text = _todo(tmp_path).read_text()
    lines = text.splitlines()
    assert lines[0] == (
        f"# Fix tunedeck error {SIG}: BackendException(network): "
        "HTTPSConnectionPool [Errno 13] Permission denied"
    )
    for heading in ("## what", "## done", "## verify", "## read first", "## excerpt"):
        assert heading in lines
    assert "## occurrences" in lines
    assert "**Classification:** Android blocked tunedeck's network. Tap Retry." in text
    assert "0.1.0+11" in text
    assert "abc1234" in text
    assert "dev1" in text
    assert "count: 1" in text
    assert "23181JEGR08034" in text
    assert f".error-reports/{name}" in text
    assert "DOCS-api.md" in text
    # Commands a session copies must each sit on one line.
    assert any("-newermt" in ln and f"'^signature: {SIG}$'" in ln for ln in lines)
    assert any("JAVA_HOME=" in ln and "phone_deploy.sh . --release" in ln for ln in lines)
    assert "frame2" in text
    assert "logcat line" not in text
    assert lines[-1] == "REMOVE ME AFTER FINISH"


def test_repeat_signature_updates_same_todo(tmp_path: Path) -> None:
    _report(tmp_path / "logs", f"dev1_20261024T080000Z_{SIG}.md")
    _scan(tmp_path)
    _report(
        tmp_path / "logs",
        f"dev1_20261024T090000Z_{SIG}.md",
        created="2026-10-24T09:00:00Z",
    )
    _scan(tmp_path)
    text = _todo(tmp_path).read_text()
    assert "count: 2" in text
    assert "first seen: 2026-10-24T08:00:00Z" in text
    assert "last seen: 2026-10-24T09:00:00Z" in text
    assert len(list((tmp_path / "repo").glob("TODO-fix-*.md"))) == 1
    assert len(list((tmp_path / "repo" / ".error-reports").iterdir())) == 2


def test_deleted_todo_recreated_as_regression(tmp_path: Path) -> None:
    _report(tmp_path / "logs", f"dev1_20261024T080000Z_{SIG}.md")
    _scan(tmp_path)
    assert "regressed" not in _todo(tmp_path).read_text()
    _todo(tmp_path).unlink()  # a session fixed it
    _report(tmp_path / "logs", f"dev1_20261025T080000Z_{SIG}.md", created="2026-10-25T08:00:00Z")
    _scan(tmp_path)
    text = _todo(tmp_path).read_text()
    assert "regressed: previously fixed" in text
    assert "count: 1" in text


def test_huge_report_and_many_occurrences_stay_under_250_lines(tmp_path: Path) -> None:
    for i in range(30):
        _report(
            tmp_path / "logs",
            f"dev1_20261024T08{i:02d}00Z_{SIG}.md",
            age=60 + 30 - i,
            created=f"2026-10-24T08:{i:02d}:00Z",
            stack_lines=2000,
        )
    _scan(tmp_path)
    text = _todo(tmp_path).read_text()
    assert len(text.splitlines()) <= MAX_LINES
    assert "count: 30" in text
    assert text.splitlines()[-1] == "REMOVE ME AFTER FINISH"


def test_already_seen_report_files_nothing(tmp_path: Path) -> None:
    name = f"dev1_20261024T080000Z_{SIG}.md"
    _report(tmp_path / "logs", name)
    (tmp_path / "state.json").write_text(json.dumps({"seen": {name: SIG}}))
    _scan(tmp_path)
    assert not _todo(tmp_path).exists()


def test_missing_repo_is_skipped_not_fatal(tmp_path: Path) -> None:
    _report(tmp_path / "logs", f"dev1_20261024T080000Z_{SIG}.md")
    missing = tmp_path / "nope"
    log_inbox.scan(tmp_path / "logs", tmp_path / "state.json", now=NOW, repo=missing)
    assert not missing.exists()
    # Not marked filed: a later TODO for this signature is not a "regression".
    _report(tmp_path / "logs", f"dev1_20261024T090000Z_{SIG}.md")
    _scan(tmp_path)
    assert "regressed" not in _todo(tmp_path).read_text()


def test_no_notify_anywhere() -> None:
    source = Path(log_inbox.__file__).read_text()
    assert "notify" not in source
    assert "subprocess" not in source


def test_latest_link_points_at_newest_report(tmp_path: Path) -> None:
    _report(tmp_path / "logs", "dev1_20261024T070000Z_bbbbbbbbbbbb.md", "bbbbbbbbbbbb", age=120)
    newest = _report(tmp_path / "logs", f"dev1_20261024T080000Z_{SIG}.md")
    _scan(tmp_path)
    assert (tmp_path / "logs" / "latest-error.md").resolve() == newest


def test_growing_and_foreign_files_are_skipped(tmp_path: Path) -> None:
    name = f"dev1_20261024T080000Z_{SIG}.md"
    path = _report(tmp_path / "logs", name, age=1)
    (tmp_path / "logs" / "errors" / "notes.md").write_text("hello")
    os.utime(tmp_path / "logs" / "errors" / "notes.md", (NOW - 60, NOW - 60))
    assert _scan(tmp_path) == 1
    assert list((tmp_path / "repo").iterdir()) == []
    # The growing one is picked up on a later pass, once it settled.
    os.utime(path, (NOW - 60, NOW - 60))
    assert _scan(tmp_path) == 0
    assert _todo(tmp_path).exists()


def test_report_without_error_section_still_files(tmp_path: Path) -> None:
    errors = tmp_path / "logs" / "errors"
    errors.mkdir(parents=True)
    path = errors / "drill_x_bbbbbbbbbbbb.md"
    path.write_text(
        "---\nkind: tunedeck-error-report\nsignature: bbbbbbbbbbbb\n"
        "created: 2026-10-24T00:00:00Z\n---\n# tunedeck error report (drill)\n"
        "DrillError: test of the TODO path\n"
    )
    os.utime(path, (NOW - 60, NOW - 60))
    _scan(tmp_path)
    text = _todo(tmp_path, "bbbbbbbbbbbb").read_text()
    assert text.startswith("# Fix tunedeck error bbbbbbbbbbbb: DrillError: test of")
    assert "Classification: (none)" in text
    assert "DrillError: test of the TODO path" in text.split("## excerpt")[1]


def test_prune_drops_old_logs_and_leaves_repo_copies(tmp_path: Path) -> None:
    root = tmp_path / "logs"
    old = root / "logs" / "dev1" / "2026-09-01" / "080000Z.log"
    new = root / "logs" / "dev1" / "2026-10-24" / "080000Z.log"
    for p, age_days in ((old, 15), (new, 1)):
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text("x")
        t = NOW - age_days * 86400
        os.utime(p, (t, t))
    old_err = _report(root, f"dev1_20260901T080000Z_{SIG}.md", age=15 * 86400)
    _scan(tmp_path)
    copy = tmp_path / "repo" / ".error-reports" / old_err.name
    os.utime(copy, (NOW - 30 * 86400, NOW - 30 * 86400))
    log_inbox.prune(root, now=NOW)
    assert not old.exists()
    assert not old.parent.exists()
    assert new.exists()
    assert not old_err.exists()
    assert copy.exists()
    assert _todo(tmp_path).exists()


def test_scan_without_errors_dir_is_quiet(tmp_path: Path) -> None:
    assert _scan(tmp_path) == 0
    assert list((tmp_path / "repo").iterdir()) == []

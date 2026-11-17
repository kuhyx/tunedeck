"""Tests for migrating the TODO-fix files older inbox versions wrote."""

from pathlib import Path

import pytest
from inbox_support import HEADLINE, LEGACY_HEAD, SIG, entries, report, scan

import log_inbox


def test_legacy_inbox_todos_are_deleted(tmp_path: Path, capsys: pytest.CaptureFixture[str]) -> None:
    repo = tmp_path / "repo"
    repo.mkdir()
    ours = repo / "TODO-fix-0123456789ab.md"
    ours.write_text(f"{LEGACY_HEAD}0123456789ab: Boom\n\n## what\n")
    kept = {
        "TODO-fix-0123456789AB.md": f"{LEGACY_HEAD}x\n",
        "TODO-fix-0123456789abc.md": f"{LEGACY_HEAD}x\n",
        "TODO-fix-aaaaaaaaaaaa.md": "# Someone else's task\n",
        "TODO-fix-bbbbbbbbbbbb.txt": f"{LEGACY_HEAD}x\n",
        "README.md": f"{LEGACY_HEAD}x\n",
    }
    for name, text in kept.items():
        (repo / name).write_text(text)
    assert scan(tmp_path) == 0  # no errors/ dir at all: cleanup still runs
    assert not ours.exists()
    assert sorted(p.name for p in repo.iterdir()) == sorted(kept)
    # No copy to migrate: deleted anyway, but the signature is logged.
    assert entries(tmp_path) == []
    assert "0123456789ab" in capsys.readouterr().err


def _legacy(repo: Path, sig: str, read_first: list[str]) -> Path:
    todo = repo / f"TODO-fix-{sig}.md"
    lines = [f"{LEGACY_HEAD}{sig}: Boom", "", "## read first"]
    lines += [f"- .error-reports/{name}" for name in read_first]
    lines += ["- (3 older copies in .error-reports/)", "- DOCS-api.md", "", "## excerpt"]
    todo.write_text("\n".join(lines) + "\n")
    return todo


def _copy(tmp: Path, name: str, created: str) -> None:
    """Put a report copy into the repo's .error-reports/, as the old inbox did."""
    src = report(tmp / "elsewhere", name, created=created)
    copies = tmp / "repo" / ".error-reports"
    copies.mkdir(parents=True, exist_ok=True)
    src.replace(copies / name)


def test_legacy_todo_spools_its_newest_named_copy(tmp_path: Path) -> None:
    (tmp_path / "repo").mkdir()
    newest, older = f"dev1_20261108T070000Z_{SIG}.md", f"dev1_20261107T070000Z_{SIG}.md"
    _copy(tmp_path, older, "2026-11-07T07:00:00Z")
    _copy(tmp_path, newest, "2026-11-08T07:00:00Z")
    todo = _legacy(tmp_path / "repo", SIG, [newest, older])
    scan(tmp_path)
    scan(tmp_path)
    assert not todo.exists()
    [entry] = entries(tmp_path)
    assert entry["at"] == "2026-11-08T07:00:00Z"
    assert entry["error"] == HEADLINE
    assert entry["build"] == 11


def test_legacy_todo_falls_back_to_newest_copy_by_name(tmp_path: Path) -> None:
    (tmp_path / "repo").mkdir()
    _copy(tmp_path, f"dev1_20261101T070000Z_{SIG}.md", "2026-11-01T07:00:00Z")
    _copy(tmp_path, f"dev1_20261102T070000Z_{SIG}.md", "2026-11-02T07:00:00Z")
    _copy(tmp_path, "dev1_20261109T070000Z_bbbbbbbbbbbb.md", "2026-11-09T07:00:00Z")
    todo = _legacy(tmp_path / "repo", SIG, [f"dev1_20261108T070000Z_{SIG}.md"])
    scan(tmp_path)
    assert not todo.exists()
    assert [e["at"] for e in entries(tmp_path)] == ["2026-11-02T07:00:00Z"]


def test_legacy_todo_kept_when_spool_write_fails(tmp_path: Path) -> None:
    (tmp_path / "repo").mkdir()
    name = f"dev1_20261108T070000Z_{SIG}.md"
    _copy(tmp_path, name, "2026-11-08T07:00:00Z")
    todo = _legacy(tmp_path / "repo", SIG, [name])
    (tmp_path / "xdg").write_text("a file where the state dir should be")
    scan(tmp_path)
    assert todo.exists()
    (tmp_path / "xdg").unlink()
    scan(tmp_path)
    assert not todo.exists()
    assert len(entries(tmp_path)) == 1


def test_install_runs_one_scan_non_fatally() -> None:
    script = (Path(log_inbox.__file__).parent / "install.sh").read_text()
    assert "systemctl --user start tunedeck-errors.service ||\n" in script

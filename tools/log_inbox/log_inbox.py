"""PC side of tunedeck's log upload: spool error reports to app-errors, prune.

The phone PUTs reports to dufs, which stores them under ~/data/cloud. This
never starts a Claude session and raises no popups (kuhy's calls, 2026-10-24).
Each new report becomes one line in the shared app-errors spool
(``$XDG_STATE_HOME/app-errors-spool/tunedeck.jsonl``); the ``app-errors
ingest`` timer groups the lines by signature and files a ticket per open one
(kuhyx/utils ``DOCS-app-errors.md``). The full report is also copied into the
git-ignored ``<repo>/.error-reports/`` for the session that fixes it, and
``latest-error.md`` keeps pointing at the newest report. Each scan also reads
the uploaded logs for songs YouTube refuses to serve (``playback.py``). Each scan deletes the
``TODO-fix-<signature>.md`` files older versions of this inbox wrote.

Usage: ``python3 log_inbox.py scan|prune [--root DIR] [--state FILE] [--repo DIR]``
"""

from __future__ import annotations

import argparse
import json
import sys
import time
from pathlib import Path

from filing import Report, copy_report, iso, legacy_copy, legacy_todos, parse_report, spool
from playback import entry, refused_processes

DEFAULT_ROOT = Path.home() / "data" / "cloud" / "tunedeck-logs"
DEFAULT_STATE = Path.home() / ".local" / "state" / "tunedeck-log-inbox" / "state.json"
DEFAULT_REPO = Path.home() / "src" / "tunedeck"
SETTLE_S = 10.0
"""A report modified more recently than this may still be uploading."""
KEEP_DAYS = 14
LATEST = "latest-error.md"

State = dict[str, dict[str, str]]


def _load(state_path: Path) -> State:
    """Return what was already spooled; tolerates the old ``filed`` key."""
    try:
        data = json.loads(state_path.read_text())
    except OSError, ValueError:
        data = {}
    return {"seen": data.get("seen", {}), "refused": data.get("refused", {})}


def _save(state_path: Path, state: State) -> None:
    state_path.parent.mkdir(parents=True, exist_ok=True)
    tmp = state_path.with_suffix(".tmp")
    tmp.write_text(json.dumps(state, indent=1, sort_keys=True))
    tmp.replace(state_path)


def _log(message: str) -> None:
    """Stderr lands in the user journal (``journalctl --user -u tunedeck-errors``)."""
    sys.stderr.write(f"log_inbox: {message}\n")


def scan(root: Path, state_path: Path, *, now: float, repo: Path) -> int:
    """Spool every new settled report once; returns reports left unsettled."""
    if repo.is_dir():
        _migrate_legacy(repo)
    _spool_refused(root / "logs", state_path)
    errors = root / "errors"
    if not errors.is_dir():
        return 0
    state = _load(state_path)
    unsettled = 0
    reports = sorted(errors.glob("*.md"), key=lambda p: p.stat().st_mtime)
    for path in reports:
        if path.name in state["seen"]:
            continue
        mtime = path.stat().st_mtime
        if now - mtime < SETTLE_S:
            unsettled += 1
            continue
        report = parse_report(path)
        if report is not None and not _file(root, repo, report, mtime):
            continue  # not marked seen: the next scan retries it
        state["seen"][path.name] = report.signature if report else "-"
        # Saved per report: a crash later in the loop must not spool it twice.
        _save(state_path, state)
    return unsettled


def _spool_refused(logs: Path, state_path: Path) -> None:
    """Spool one entry per app process whose songs YouTube refused to serve."""
    state = _load(state_path)
    known = state["refused"]
    found = refused_processes(logs)
    # Only processes still in the logs are remembered: pids come round again.
    state["refused"] = {process: at for process, at in known.items() if process in found}
    for process in sorted(found.keys() - known.keys()):
        try:
            spool(entry(found[process]))
        except OSError as exc:
            _log(f"could not spool the refused songs of {process}: {exc}")
            continue
        state["refused"][process] = iso(found[process])
    if state["refused"] != known:
        _save(state_path, state)


def _migrate_legacy(repo: Path) -> None:
    """Spool each legacy TODO's newest report copy, then delete the TODO.

    A TODO whose copy cannot be spooled stays for the next scan; one with no
    copy left is deleted anyway, its signature logged.
    """
    for todo in legacy_todos(repo):
        sig = todo.stem.removeprefix("TODO-fix-")
        copy = legacy_copy(repo, todo)
        report = parse_report(copy) if copy else None
        if report is None:
            _log(f"legacy {todo.name}: no report copy left, signature {sig} not spooled")
        else:
            try:
                spool(report.entry(report.path.stat().st_mtime))
            except OSError as exc:
                _log(f"could not spool legacy {todo.name}: {exc}")
                continue
        todo.unlink(missing_ok=True)
        _log(f"deleted legacy {todo.name} from {repo}")


def _file(root: Path, repo: Path, report: Report, mtime: float) -> bool:
    """Spool ``report`` and copy it into ``repo``; False when the spool write failed."""
    try:
        spool(report.entry(mtime))
    except OSError as exc:
        _log(f"could not spool {report.path.name}: {exc}")
        return False
    _point_latest(root, report.path)
    if not repo.is_dir():
        _log(f"repo {repo} missing; not copying {report.path.name}")
        return True
    try:
        copy_report(repo, report)
    except OSError as exc:
        _log(f"could not copy {report.path.name} into {repo}: {exc}")
    return True


def _point_latest(root: Path, path: Path) -> None:
    link = root / LATEST
    tmp = root / f".{LATEST}.tmp"
    tmp.unlink(missing_ok=True)
    tmp.symlink_to(path)
    tmp.replace(link)


def prune(root: Path, *, now: float, keep_days: int = KEEP_DAYS) -> None:
    """Delete logs and reports older than ``keep_days``, then empty dirs.

    Only ``root`` is touched; the repo's git-ignored ``.error-reports/``
    copies stay for whoever works on the ticket.
    """
    cutoff = now - keep_days * 86400
    for sub in ("logs", "errors"):
        base = root / sub
        if not base.is_dir():
            continue
        for path in base.rglob("*"):
            if path.is_file() and path.stat().st_mtime < cutoff:
                path.unlink()
        dirs = sorted((d for d in base.rglob("*") if d.is_dir()), reverse=True)
        for d in dirs:
            if not any(d.iterdir()):
                d.rmdir()


def main(argv: list[str] | None = None) -> int:
    """CLI entry point."""
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("command", choices=["scan", "prune"])
    ap.add_argument("--root", type=Path, default=DEFAULT_ROOT)
    ap.add_argument("--state", type=Path, default=DEFAULT_STATE)
    ap.add_argument("--repo", type=Path, default=DEFAULT_REPO)
    args = ap.parse_args(argv)
    if args.command == "prune":
        prune(args.root, now=time.time())
        return 0
    # PathChanged fires as an upload starts; wait out one still in flight.
    for _ in range(3):
        if scan(args.root, args.state, now=time.time(), repo=args.repo) == 0:
            break
        time.sleep(SETTLE_S + 1)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

"""PC side of tunedeck's log upload: file error reports as TODO-fix tasks, prune.

The phone PUTs reports to dufs, which stores them under ~/data/cloud. This
never starts a Claude session and raises no popups (kuhy's calls, 2026-10-24).
Each new report is copied into ``<repo>/.error-reports/`` and recorded in
``<repo>/TODO-fix-<signature>.md``, so the next session in the repo finds it.
Those files stay untracked: a background job must not commit into a checkout
other sessions are working in. ``latest-error.md`` keeps pointing at the
newest report.

Usage: ``python3 log_inbox.py scan|prune [--root DIR] [--state FILE] [--repo DIR]``
"""

from __future__ import annotations

import argparse
import json
import sys
import time
from pathlib import Path

from filing import Record, file_report, parse_report

DEFAULT_ROOT = Path.home() / "data" / "cloud" / "tunedeck-logs"
DEFAULT_STATE = Path.home() / ".local" / "state" / "tunedeck-log-inbox" / "state.json"
DEFAULT_REPO = Path.home() / "src" / "tunedeck"
SETTLE_S = 10.0
"""A report modified more recently than this may still be uploading."""
KEEP_DAYS = 14
LATEST = "latest-error.md"

State = dict[str, dict]


def _load(state_path: Path) -> State:
    try:
        data = json.loads(state_path.read_text())
    except OSError, ValueError:
        data = {}
    return {"seen": data.get("seen", {}), "filed": data.get("filed", {})}


def _save(state_path: Path, state: State) -> None:
    state_path.parent.mkdir(parents=True, exist_ok=True)
    tmp = state_path.with_suffix(".tmp")
    tmp.write_text(json.dumps(state, indent=1, sort_keys=True))
    tmp.replace(state_path)


def _log(message: str) -> None:
    """Stderr lands in the user journal (``journalctl --user -u tunedeck-errors``)."""
    sys.stderr.write(f"log_inbox: {message}\n")


def scan(root: Path, state_path: Path, *, now: float, repo: Path) -> int:
    """File every new settled report into ``repo``; returns reports left unsettled."""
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
        state["seen"][path.name] = report.signature if report else "-"
        if report is None:
            continue
        _point_latest(root, path)
        if not repo.is_dir():
            _log(f"repo {repo} missing; not filing {path.name}")
            continue
        created = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(mtime))
        previous: Record | None = state["filed"].get(report.signature)
        try:
            # Recorded only once written: a failed write must not later read
            # as "previously fixed".
            state["filed"][report.signature] = file_report(repo, report, previous, created)
        except OSError as exc:
            _log(f"could not file {path.name} into {repo}: {exc}")
    _save(state_path, state)
    return unsettled


def _point_latest(root: Path, path: Path) -> None:
    link = root / LATEST
    tmp = root / f".{LATEST}.tmp"
    tmp.unlink(missing_ok=True)
    tmp.symlink_to(path)
    tmp.replace(link)


def prune(root: Path, *, now: float, keep_days: int = KEEP_DAYS) -> None:
    """Delete logs and reports older than ``keep_days``, then empty dirs.

    Only ``root`` is touched; the repo's ``.error-reports/`` copies live on
    until the session that fixes the error deletes them.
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

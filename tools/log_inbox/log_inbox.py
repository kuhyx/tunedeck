"""PC side of tunedeck's log upload: notify on new error reports, prune old logs.

The phone PUTs reports to dufs, which stores them under ~/data/cloud. This
never starts a Claude session (kuhy's call, 2026-10-24): it raises a desktop
notification and keeps ``latest-error.md`` pointing at the newest report, so
handing one to Claude is "fix ~/data/cloud/tunedeck-logs/latest-error.md".

Usage: ``python3 log_inbox.py scan|prune [--root DIR] [--state FILE]``
"""

from __future__ import annotations

import argparse
import json
import subprocess
import time
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path

DEFAULT_ROOT = Path.home() / "data" / "cloud" / "tunedeck-logs"
DEFAULT_STATE = Path.home() / ".local" / "state" / "tunedeck-log-inbox" / "state.json"
REPORT_KIND = "tunedeck-error-report"
SETTLE_S = 10.0
"""A report modified more recently than this may still be uploading."""
KEEP_DAYS = 14
LATEST = "latest-error.md"
FRONT_MATTER_PARTS = 3
"""Text before the opening ``---``, the header, the body."""

Notify = Callable[[str, str], None]


@dataclass(frozen=True)
class Report:
    """One parsed error report."""

    path: Path
    signature: str
    headline: str


def parse_report(path: Path) -> Report | None:
    """Parse ``path``; None when it is not a tunedeck error report."""
    try:
        text = path.read_text(errors="replace")
    except OSError:
        return None
    parts = text.split("---\n", 2)
    if len(parts) < FRONT_MATTER_PARTS or parts[0].strip():
        return None
    header = dict(line.split(":", 1) for line in parts[1].splitlines() if ":" in line)
    header = {k.strip(): v.strip() for k, v in header.items()}
    if header.get("kind") != REPORT_KIND or not header.get("signature"):
        return None
    return Report(path, header["signature"], _headline(parts[2]))


def _headline(body: str) -> str:
    """Pick the first line naming the error, else the first non-title line."""
    lines = [ln.strip() for ln in body.splitlines() if ln.strip()]
    for ln in lines:
        if "Error" in ln or "Exception" in ln:
            return ln[:200]
    rest = [ln for ln in lines if not ln.startswith("#")]
    return rest[0][:200] if rest else "(empty report)"


def _load(state_path: Path) -> dict[str, dict[str, str]]:
    try:
        data = json.loads(state_path.read_text())
    except OSError, ValueError:
        data = {}
    return {"seen": data.get("seen", {}), "notified": data.get("notified", {})}


def _save(state_path: Path, state: dict[str, dict[str, str]]) -> None:
    state_path.parent.mkdir(parents=True, exist_ok=True)
    tmp = state_path.with_suffix(".tmp")
    tmp.write_text(json.dumps(state, indent=1, sort_keys=True))
    tmp.replace(state_path)


def scan(root: Path, state_path: Path, *, now: float, notify: Notify) -> int:
    """Notify once per new signature per day; returns reports left unsettled."""
    errors = root / "errors"
    if not errors.is_dir():
        return 0
    state = _load(state_path)
    day = time.strftime("%Y-%m-%d", time.gmtime(now))
    unsettled = 0
    reports = sorted(errors.glob("*.md"), key=lambda p: p.stat().st_mtime)
    for path in reports:
        if path.name in state["seen"]:
            continue
        if now - path.stat().st_mtime < SETTLE_S:
            unsettled += 1
            continue
        report = parse_report(path)
        state["seen"][path.name] = report.signature if report else "-"
        if report is None:
            continue
        _point_latest(root, path)
        if state["notified"].get(report.signature) == day:
            continue
        state["notified"][report.signature] = day
        notify(
            f"tunedeck error {report.signature}",
            f"{report.headline}\n{path}",
        )
    _save(state_path, state)
    return unsettled


def _point_latest(root: Path, path: Path) -> None:
    link = root / LATEST
    tmp = root / f".{LATEST}.tmp"
    tmp.unlink(missing_ok=True)
    tmp.symlink_to(path)
    tmp.replace(link)


def prune(root: Path, *, now: float, keep_days: int = KEEP_DAYS) -> None:
    """Delete logs and reports older than ``keep_days``, then empty dirs."""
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


def desktop_notify(title: str, body: str) -> None:
    """Raise a desktop notification; a missing session bus is not fatal."""
    subprocess.run(
        ["/usr/bin/notify-send", "--app-name=tunedeck", "-u", "critical", title, body],
        check=False,
    )


def main(argv: list[str] | None = None) -> int:
    """CLI entry point."""
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("command", choices=["scan", "prune"])
    ap.add_argument("--root", type=Path, default=DEFAULT_ROOT)
    ap.add_argument("--state", type=Path, default=DEFAULT_STATE)
    args = ap.parse_args(argv)
    if args.command == "prune":
        prune(args.root, now=time.time())
        return 0
    # PathChanged fires as an upload starts; wait out one still in flight.
    for _ in range(3):
        if scan(args.root, args.state, now=time.time(), notify=desktop_notify) == 0:
            break
        time.sleep(SETTLE_S + 1)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

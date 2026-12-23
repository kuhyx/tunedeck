"""Turn a tunedeck error report into one app-errors spool entry.

The shared pipeline (kuhyx/utils ``DOCS-app-errors.md``) reads one JSON line
per report from ``$XDG_STATE_HOME/app-errors-spool/<app>.jsonl``, groups the
lines by signature and turns each open signature into a ticket. The ingest
computes the signature from ``error``, ``stack``, ``mark`` and ``route``; this
module only extracts those fields from the report the phone uploaded.
"""

from __future__ import annotations

import json
import os
import re
import shutil
import time
from dataclasses import dataclass
from pathlib import Path

APP = "tunedeck"
REPO = "kuhyx/tunedeck"
MARK = "package:tunedeck"
"""No trailing slash: the app's frames live in ``package:tunedeck_backend/``,
``package:tunedeck_player/`` and the other ``tunedeck_*`` packages."""
REPORT_KIND = "tunedeck-error-report"
FRONT_MATTER_PARTS = 3
"""Text before the opening ``---``, the header, the body."""
COPIES = ".error-reports"
STACK_MAX = 50
"""Frames kept per entry: a stack overflow must not make one huge line."""
LEGACY_TODO = re.compile(r"TODO-fix-[0-9a-f]{12}\.md")
LEGACY_HEAD = "# Fix tunedeck error "
PLUMBING = (
    "package:tunedeck_backend/src/report_break.dart",
    "package:tunedeck_backend/src/diag/",
)
"""Frames of the reporting code itself, never where the bug is."""
_FRAME = re.compile(r"^#\d+\s+\S")
_VERSION = re.compile(r"^(?P<version>[^+\s]+)\+(?P<build>\d+)$")
_ISO_Z = re.compile(r"^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d+)?Z$")


@dataclass(frozen=True)
class Report:
    """One parsed error report."""

    path: Path
    signature: str
    header: dict[str, str]
    body: str

    def _error_section(self) -> list[str]:
        lines = [ln.strip() for ln in self.body.splitlines() if ln.strip()]
        if "## Error" not in lines:
            return []
        section = lines[lines.index("## Error") + 1 :]
        ends = [i for i, ln in enumerate(section) if ln.startswith("#")]
        return section[: ends[0]] if ends else section

    @property
    def headline(self) -> str:
        """The error line: first line inside ``## Error``, else any error line."""
        for ln in self._error_section():
            if not ln.startswith(("- ", "~~~")):
                return ln[:200]
        lines = [ln.strip() for ln in self.body.splitlines() if ln.strip()]
        rest = [ln for ln in lines if not ln.startswith("#")]
        for ln in rest:
            if "Error" in ln or "Exception" in ln:
                return ln[:200]
        return rest[0][:200] if rest else "(empty report)"

    @property
    def where(self) -> str | None:
        """The ``- where:`` line of ``## Error``: the screen or hook that reported."""
        for ln in self._error_section():
            if ln.startswith("- where:"):
                return ln.removeprefix("- where:").strip() or None
        return None

    @property
    def kind(self) -> str:
        """The app-errors kind: uncaught hooks by name, caught breaks as ``ui.error``."""
        where = self.where
        if where is None or where.startswith("flutter"):
            return "uncaught.flutter"
        if where == "platform":
            return "uncaught.platform"
        return "ui.error"

    @property
    def stack(self) -> list[str]:
        """The Dart frames (``#3 Foo.bar (package:...)``) in the body, minus plumbing."""
        frames = [
            ln.strip()
            for ln in self.body.splitlines()
            if _FRAME.match(ln.strip()) and not any(p in ln for p in PLUMBING)
        ]
        return frames[:STACK_MAX]

    def entry(self, fallback_at: float) -> dict[str, object]:
        """Return the spool entry; ``fallback_at`` is used when ``created`` is unusable."""
        created = self.header.get("created", "")
        at = created if _ISO_Z.match(created) else iso(fallback_at)
        entry: dict[str, object] = {
            "at": at,
            "build": 0,
            "error": self.headline,
            "kind": self.kind,
            "mark": MARK,
            "repo": REPO,
            "stack": self.stack,
        }
        if match := _VERSION.match(self.header.get("app_version", "")):
            entry |= {"build": int(match["build"]), "version": match["version"]}
        if self.where:
            entry["route"] = self.where
        return entry


def iso(epoch: float) -> str:
    """Return ``epoch`` seconds as the UTC time stamp app-errors reads."""
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(epoch))


def parse_report(path: Path) -> Report | None:
    """Parse ``path``; None when it is not a tunedeck error report."""
    try:
        text = path.read_text(errors="replace")
    except OSError:
        return None
    parts = text.split("---\n", 2)
    if len(parts) < FRONT_MATTER_PARTS or parts[0].strip():
        return None
    pairs = (line.split(":", 1) for line in parts[1].splitlines() if ":" in line)
    header = {k.strip(): v.strip() for k, v in pairs}
    if header.get("kind") != REPORT_KIND or not header.get("signature"):
        return None
    return Report(path, header["signature"], header, parts[2])


def spool_file() -> Path:
    """Where tunedeck's entries go; the same base the app-errors ingest reads."""
    base = os.environ.get("XDG_STATE_HOME") or str(Path.home() / ".local" / "state")
    return Path(base) / "app-errors-spool" / f"{APP}.jsonl"


def spool(entry: dict[str, object]) -> None:
    """Append ``entry`` as one JSON line to the spool."""
    path = spool_file()
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a", encoding="utf-8") as f:
        f.write(json.dumps(entry, sort_keys=True) + "\n")


def copy_report(repo: Path, report: Report) -> None:
    """Copy the full report into the repo's git-ignored ``.error-reports/``."""
    copies = repo / COPIES
    copies.mkdir(exist_ok=True)
    shutil.copyfile(report.path, copies / report.path.name)


def legacy_todos(repo: Path) -> list[Path]:
    """Return the ``TODO-fix-<signature>.md`` files this inbox used to write.

    Only exact inbox names whose first line is the inbox's heading count, so
    a hand-written task with a similar name is never touched.
    """
    found = []
    for path in sorted(repo.glob("TODO-fix-*.md")):
        if not LEGACY_TODO.fullmatch(path.name) or not path.is_file():
            continue
        try:
            with path.open(encoding="utf-8", errors="replace") as f:
                if f.readline().startswith(LEGACY_HEAD):
                    found.append(path)
        except OSError:
            continue
    return found


def legacy_copy(repo: Path, todo: Path) -> Path | None:
    """Return the newest report copy ``todo`` is about, None when none is left.

    The TODO's ``read first`` list names copies newest first; when none of
    them exists any more, the newest ``*_<signature>.md`` by name stands in.
    """
    copies = repo / COPIES
    prefix = f"- {COPIES}/"
    try:
        lines = todo.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError:
        lines = []
    for ln in lines:
        name = ln.removeprefix(prefix).strip()
        if ln.startswith(prefix) and "/" not in name and (copies / name).is_file():
            return copies / name
    sig = todo.stem.removeprefix("TODO-fix-")
    named = sorted(copies.glob(f"*_{sig}.md")) if copies.is_dir() else []
    return named[-1] if named else None

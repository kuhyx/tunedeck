"""Turn a tunedeck error report into a ``TODO-fix-<signature>.md`` task.

The TODO is rendered whole from the inbox state on every occurrence rather
than parsed back from disk: a Claude session works on the file and then
deletes it, so the state is the only copy the inbox can trust. The file must
stay under the repo's 250-line gate however big the report is, hence the caps.
"""

from __future__ import annotations

import shutil
from dataclasses import dataclass
from pathlib import Path
from typing import TypedDict

REPORT_KIND = "tunedeck-error-report"
FRONT_MATTER_PARTS = 3
"""Text before the opening ``---``, the header, the body."""
COPIES = ".error-reports"
EXCERPT_MAX = 80
FALLBACK_MAX = 40
"""Body lines kept when a report has no ``## Error`` section."""
LINE_MAX = 300
OCCURRENCES_MAX = 20
READ_FIRST_MAX = 5
MARKER = "REMOVE ME AFTER FINISH"


class Record(TypedDict):
    """What the inbox state keeps per filed signature."""

    first: str
    count: int
    occurrences: list[dict[str, str]]
    regressed: bool


@dataclass(frozen=True)
class Report:
    """One parsed error report."""

    path: Path
    signature: str
    header: dict[str, str]
    body: str

    @property
    def headline(self) -> str:
        """The error line: first line inside ``## Error``, else any error line."""
        lines = [ln.strip() for ln in self.body.splitlines() if ln.strip()]
        if "## Error" in lines:
            for ln in lines[lines.index("## Error") + 1 :]:
                if ln.startswith("#"):
                    break
                if not ln.startswith(("- ", "~~~")):
                    return ln[:200]
        rest = [ln for ln in lines if not ln.startswith("#")]
        for ln in rest:
            if "Error" in ln or "Exception" in ln:
                return ln[:200]
        return rest[0][:200] if rest else "(empty report)"

    @property
    def classification(self) -> str:
        """The report's ``**Classification:**`` line, if it has one."""
        for ln in self.body.splitlines():
            if ln.startswith("**Classification:**"):
                return ln.strip()[:LINE_MAX]
        return "Classification: (none)"

    def excerpt(self) -> list[str]:
        """Return the ``## Error`` section (message + stacks), never the log dumps."""
        lines = self.body.splitlines()
        heads = [i for i, ln in enumerate(lines) if ln.strip() == "## Error"]
        if heads:
            start = heads[0]
            ends = [j for j in range(start + 1, len(lines)) if lines[j].startswith("## ")]
            picked = lines[start : ends[0] if ends else len(lines)]
        else:
            picked = [ln for ln in lines if ln.strip()][:FALLBACK_MAX]
        if len(picked) > EXCERPT_MAX:
            more = len(picked) - EXCERPT_MAX
            picked = [*picked[:EXCERPT_MAX], f"... ({more} more lines in the full report)"]
        return [ln[:LINE_MAX] for ln in picked]

    def occurrence(self, fallback_created: str) -> dict[str, str]:
        """Return the facts one occurrence line in the TODO records."""
        h = self.header
        return {
            "created": h.get("created") or fallback_created,
            "device": h.get("device", "?"),
            "app_version": h.get("app_version", "?"),
            "git_sha": h.get("git_sha", "?"),
            "file": self.path.name,
        }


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


def todo_path(repo: Path, signature: str) -> Path:
    """Where the task for ``signature`` lives."""
    return repo / f"TODO-fix-{signature}.md"


def file_report(repo: Path, report: Report, record: Record | None, created: str) -> Record:
    """Copy ``report`` into the repo and (re)write its TODO; returns the new record.

    ``record`` is the state kept for this signature, None if never filed. A
    record whose TODO is gone means a session fixed it: start over, regressed.
    """
    copies = repo / COPIES
    copies.mkdir(exist_ok=True)
    shutil.copyfile(report.path, copies / report.path.name)
    todo = todo_path(repo, report.signature)
    occ = report.occurrence(created)
    if record is None or not todo.exists():
        regressed = record is not None
        record = Record(first=occ["created"], count=0, occurrences=[], regressed=regressed)
    record = Record(
        first=record["first"],
        count=record["count"] + 1,
        occurrences=[*record["occurrences"], occ][-OCCURRENCES_MAX:],
        regressed=record["regressed"],
    )
    tmp = repo / f".{todo.name}.tmp"
    tmp.write_text(render(report, record))
    tmp.replace(todo)
    return record


def render(report: Report, record: Record) -> str:
    """Return the whole TODO file for ``report``'s signature."""
    sig = report.signature
    occs = record["occurrences"]
    last = occs[-1]
    count = record["count"]
    lines = [
        f"# Fix tunedeck error {sig}: {report.headline[:120]}",
        "",
        "## what",
        f"The phone uploaded error reports with signature `{sig}`. Find and fix the cause.",
        f"- error: {report.headline}",
        f"- {report.classification}",
        (
            f"- device: {last['device']}, app_version: {last['app_version']}, "
            f"git_sha: {last['git_sha']} (latest occurrence)"
        ),
        f"- first seen: {record['first']}, last seen: {last['created']}, count: {count}",
    ]
    if record["regressed"]:
        lines.append("- regressed: previously fixed (its TODO was deleted, then it came back)")
    lines += [
        "- filed by tools/log_inbox (PC log inbox); untracked, never committed by it",
        "",
        "## done",
        "- a regression test reproducing this failure is red before the fix, green after",
        "- `flutter test --reporter=compact` exits 0",
        "- `(cd core && .venv/bin/python -m pytest -q)` exits 0",
        "- after the fixed build is deployed, this prints nothing:",
        (
            "  `find ~/data/cloud/tunedeck-logs/errors -name '*.md' -newermt '<deploy time>'"
            f" -exec grep -l '^signature: {sig}$' {{}} +`"
        ),
        "",
        "## verify",
        "Pixel 6a `23181JEGR08034`. Deploy the release build with",
        (
            "`JAVA_HOME=/usr/lib/jvm/java-21-openjdk"
            " ~/.claude/scripts/phone_deploy.sh . --release --stage <step>`,"
        ),
        "then reproduce the failing flow (`where:` in the excerpt) through",
        "`~/.claude/scripts/phone_vd.sh`; no new report with this signature may arrive.",
        "",
        "## read first",
    ]
    shown = occs[-READ_FIRST_MAX:]
    lines += [f"- {COPIES}/{o['file']}" for o in reversed(shown)]
    if count > len(shown):
        lines.append(f"- ({count - len(shown)} older copies in {COPIES}/)")
    lines += ["- DOCS-api.md", "- CLAUDE.md", "", "## excerpt", f"From {COPIES}/{last['file']}:"]
    lines += ["~~~~text", *report.excerpt(), "~~~~", "", "## occurrences"]
    lines.append(f"total: {count} (last {len(occs)} listed, newest first)")
    lines += [
        f"- {o['created']} device={o['device']} app={o['app_version']} "
        f"sha={o['git_sha']} {COPIES}/{o['file']}"
        for o in reversed(occs)
    ]
    lines += ["", MARKER]
    return "\n".join(lines) + "\n"

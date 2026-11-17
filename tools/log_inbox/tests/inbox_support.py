"""Shared helpers for the log inbox tests: fake phone reports and the spool."""

import json
import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import log_inbox

NOW = 1_800_000_000.0
SIG = "aaaaaaaaaaaa"
HEADLINE = "BackendException(network): HTTPSConnectionPool [Errno 13] Permission denied"
LEGACY_HEAD = "# Fix tunedeck error "

# Mirrors the layout the app really uploads (see a report in errors/).
REPORT = """---
kind: tunedeck-error-report
signature: {sig}
created: {created}
app_version: {version}
git_sha: abc1234
device: dev1
---
tunedeck error report — paste into Claude in ~/src/tunedeck to fix

**Classification:** Android blocked tunedeck's network. Tap Retry.

## Error
- where: {where}
- signature: {sig}

~~~text
{headline}
~~~

### Dart stack
~~~text
{stack}
~~~

## App
- version: {version}

## logcat (900 lines)
~~~text
{logcat}
~~~
"""


def report(  # noqa: PLR0913 -- test helper, keyword knobs
    root: Path,
    name: str,
    sig: str = SIG,
    *,
    age: float = 60,
    created: str = "2026-10-24T08:00:00Z",
    stack_lines: int = 3,
    version: str = "0.1.0+11",
    where: str = "BackendErrorView",
) -> Path:
    errors = root / "errors"
    errors.mkdir(parents=True, exist_ok=True)
    path = errors / name
    stack = "\n<asynchronous suspension>\n".join(
        f"#{i}      Foo.frame{i} (package:tunedeck_backend/src/y.dart:{i + 10})"
        for i in range(stack_lines)
    )
    logcat = "\n".join(f"10-24 08:00:00 I tag: logcat line {i}" for i in range(900))
    path.write_text(
        REPORT.format(
            sig=sig,
            created=created,
            stack=stack,
            logcat=logcat,
            version=version,
            where=where,
            headline=HEADLINE,
        )
    )
    os.utime(path, (NOW - age, NOW - age))
    return path


def scan(tmp: Path, repo: Path | None = None) -> int:
    repo = repo if repo is not None else tmp / "repo"
    repo.mkdir(exist_ok=True)
    return log_inbox.scan(tmp / "logs", tmp / "state.json", now=NOW, repo=repo)


def spool(tmp: Path) -> Path:
    return tmp / "xdg" / "app-errors-spool" / "tunedeck.jsonl"


def entries(tmp: Path) -> list[dict]:
    path = spool(tmp)
    if not path.exists():
        return []
    return [json.loads(ln) for ln in path.read_text().splitlines()]

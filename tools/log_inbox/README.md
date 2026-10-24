# tunedeck log inbox

PC side of the phone's error upload. The tunedeck app PUTs error reports over
the dufs WebDAV server into `~/data/cloud/tunedeck-logs/errors/*.md`.

- `tunedeck-errors.path` runs `log_inbox.py scan` when that directory changes.
  Every new report is filed as a task in the tunedeck repo (`--repo`, default
  `~/src/tunedeck`), so the next Claude session there sees it:
  - the full report is copied to `.error-reports/<report filename>`;
  - `TODO-fix-<signature>.md` is created, or rewritten with the new
    occurrence and count. It follows the TODO convention (`what` / `done` /
    `verify` / `read first`, plus an `excerpt` of the report's `## Error`
    section and an `occurrences` list), ends with the TODO removal marker,
    and is capped well under the 250-line gate.
  - Deleting the TODO marks the error fixed; if the signature comes back the
    TODO is recreated and marked `regressed: previously fixed`.
  - Nothing is staged or committed: a background job must not commit into a
    checkout other sessions work in. A missing repo is logged and skipped.
  It also points `~/data/cloud/tunedeck-logs/latest-error.md` at the newest
  report.
- `tunedeck-logs-prune.timer` runs daily and deletes logs and reports older
  than 14 days under `~/data/cloud/tunedeck-logs` only; repo copies stay.

No desktop popups, and it never starts a Claude session (user decisions,
2026-10-24).

The copies keep their `.md` name: `/.error-reports/` is git-ignored, and both
the md-naming and file-length gates skip git-ignored paths (`git check-ignore`),
in `--all` and per-file mode alike. The `TODO-fix-*.md` files are untracked but
not ignored, so `--all` does check them; they satisfy both gates.

## Install

```
tools/log_inbox/install.sh
```

User units only (`~/.config/systemd/user`); `log_inbox.py` and `filing.py`
are copied to `~/.local/share/tunedeck-log-inbox`. Rerun it after editing
either. State (reports seen, signatures filed) lives in
`~/.local/state/tunedeck-log-inbox/state.json`; errors go to
`journalctl --user -u tunedeck-errors`.

## Test

```
cd tools/log_inbox
../../core/.venv/bin/python -m pytest -q -p no:cacheprovider tests
../../core/.venv/bin/ruff check . && ../../core/.venv/bin/ruff format --check .
```

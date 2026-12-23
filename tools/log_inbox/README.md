# tunedeck log inbox

PC side of the phone's error upload. The tunedeck app PUTs error reports over
the dufs WebDAV server into `~/data/cloud/tunedeck-logs/errors/*.md`.

- `tunedeck-errors.path` runs `log_inbox.py scan` when that directory changes.
  Every new report goes into kuhy's shared app-errors pipeline (kuhyx/utils,
  `DOCS-app-errors.md`):
  - one JSON line is appended to
    `$XDG_STATE_HOME/app-errors-spool/tunedeck.jsonl` (default
    `~/.local/state`): `error` is the report's `## Error` line, `stack` its
    Dart frames minus the reporting plumbing (`reportBreak`, `diag/`), `route`
    its `where:`, `kind` `uncaught.flutter` / `uncaught.platform` / `ui.error`,
    `mark` `package:tunedeck` (it matches every `tunedeck_*` package), and
    `build` / `version` from `app_version` (`0.1.0+16` -> 16 / `0.1.0`);
  - the `app-errors ingest` timer groups the lines by signature into
    `~/.local/state/app-errors/tunedeck.json`, and the todoImplementer board
    turns each open signature into a ticket. Close one with
    `app-errors resolve tunedeck <signature>`; a report from a newer build
    reopens it;
  - each report is spooled exactly once (the state file lists the reports
    seen); a failed spool write is logged and retried on the next scan;
  - the full report is also copied to `.error-reports/<report filename>` in
    the repo (`--repo`, default `~/src/tunedeck`) for whoever fixes it. A
    missing repo is logged and skipped; nothing is staged or committed.
  - Each scan first migrates the `TODO-fix-<signature>.md` files older
    versions of this inbox wrote into the repo (exact name, first line
    `# Fix tunedeck error `; any other file is left alone): it spools the
    newest `.error-reports/` copy the TODO lists under `read first` (else the
    newest `*_<signature>.md` copy by name), then deletes the TODO. A TODO
    whose spool write fails stays for the next scan; one with no copy left is
    deleted and its signature logged.
  It also points `~/data/cloud/tunedeck-logs/latest-error.md` at the newest
  report.
- `tunedeck-errors.timer` starts the same scan each hour.
  The scan then reads the new logs in `logs/`.
  It finds the text `answers HTTP 403` there.
  The app writes this when YouTube blocks a song twice.
  The scan then adds one line for that run of the app.
  The board shows all these lines as one task.
- `tunedeck-logs-prune.timer` runs daily and deletes logs and reports older
  than 14 days under `~/data/cloud/tunedeck-logs` only; repo copies stay.

No desktop popups, and it never starts a Claude session (user decisions,
2026-10-24).

The copies keep their `.md` name: `/.error-reports/` is git-ignored, and both
the md-naming and file-length gates skip git-ignored paths (`git check-ignore`),
in `--all` and per-file mode alike.

## Install

```
tools/log_inbox/install.sh
```

User units only (`~/.config/systemd/user`); `log_inbox.py` and `filing.py`
are copied to `~/.local/share/tunedeck-log-inbox`. Rerun it after editing
either. It then runs one scan, so a deploy migrates the legacy
TODO files at once instead of on the next phone upload. State (reports already spooled) lives in
`~/.local/state/tunedeck-log-inbox/state.json`; errors go to
`journalctl --user -u tunedeck-errors`.

The script also puts the file `playback.py` in that folder.

## Test

```
cd tools/log_inbox
../../core/.venv/bin/python -m pytest -q -p no:cacheprovider tests
../../core/.venv/bin/ruff check . && ../../core/.venv/bin/ruff format --check .
```

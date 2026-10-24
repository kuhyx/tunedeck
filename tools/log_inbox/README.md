# tunedeck log inbox

PC side of the phone's error upload. The tunedeck app PUTs error reports over
the dufs WebDAV server into `~/data/cloud/tunedeck-logs/errors/*.md`.

- `tunedeck-errors.path` runs `log_inbox.py scan` when that directory changes.
  It raises one `notify-send` notification per new error signature per day and
  points `~/data/cloud/tunedeck-logs/latest-error.md` at the newest report.
- `tunedeck-logs-prune.timer` runs daily and deletes logs and reports older
  than 14 days.

It never starts a Claude session (user decision, 2026-10-24).

## Install

```
tools/log_inbox/install.sh
```

User units only (`~/.config/systemd/user`); the script is copied to
`~/.local/share/tunedeck-log-inbox`. Rerun it after editing `log_inbox.py`.
State lives in `~/.local/state/tunedeck-log-inbox/state.json`.

## Hand a report to Claude

Tell Claude: `fix ~/data/cloud/tunedeck-logs/latest-error.md`

## Test

```
cd tools/log_inbox
../../core/.venv/bin/python -m pytest -q -p no:cacheprovider tests
../../core/.venv/bin/ruff check . && ../../core/.venv/bin/ruff format --check .
```

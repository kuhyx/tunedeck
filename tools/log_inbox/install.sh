#!/bin/bash
# install.sh — install the tunedeck log inbox: a user path unit that spools
# each new error report the phone uploads to the shared app-errors pipeline
# (no popups, no commits), and a daily timer that prunes logs older than 14
# days. User units only; never starts a Claude session. Idempotent.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
readonly HERE
readonly SHARE="${HOME}/.local/share/tunedeck-log-inbox"
readonly UNITS="${HOME}/.config/systemd/user"

main() {
	mkdir -p "${SHARE}" "${UNITS}" "${HOME}/data/cloud/tunedeck-logs/errors"
	# A copy, not the checkout: the branch checked out must never be the
	# running config.
	install -m 0644 "${HERE}/log_inbox.py" "${HERE}/filing.py" "${HERE}/playback.py" "${SHARE}/"
	install -m 0644 "${HERE}"/systemd/tunedeck-* "${UNITS}/"
	systemctl --user daemon-reload
	systemctl --user enable --now tunedeck-errors.path tunedeck-errors.timer tunedeck-logs-prune.timer
	# One scan now: PathChanged only fires on the next upload, and the scan
	# migrates the legacy TODO-fix files at deploy time. A failed scan is
	# logged to the journal and must not fail the install.
	systemctl --user start tunedeck-errors.service ||
		echo "tunedeck-errors scan failed; see journalctl --user -u tunedeck-errors" >&2
	echo "tunedeck log inbox installed"
}

main "$@"

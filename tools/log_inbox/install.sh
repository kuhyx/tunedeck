#!/bin/bash
# install.sh — install the tunedeck log inbox: a user path unit that raises a
# desktop notification for each new error report the phone uploads, and a
# daily timer that prunes logs older than 14 days. User units only; never
# starts a Claude session. Idempotent.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
readonly HERE
readonly SHARE="${HOME}/.local/share/tunedeck-log-inbox"
readonly UNITS="${HOME}/.config/systemd/user"

main() {
	command -v notify-send >/dev/null || sudo pacman -S --needed --noconfirm libnotify
	mkdir -p "${SHARE}" "${UNITS}" "${HOME}/data/cloud/tunedeck-logs/errors"
	# A copy, not the checkout: the branch checked out must never be the
	# running config.
	install -m 0644 "${HERE}/log_inbox.py" "${SHARE}/log_inbox.py"
	install -m 0644 "${HERE}"/systemd/tunedeck-* "${UNITS}/"
	systemctl --user daemon-reload
	systemctl --user enable --now tunedeck-errors.path tunedeck-logs-prune.timer
	echo "tunedeck log inbox installed"
}

main "$@"

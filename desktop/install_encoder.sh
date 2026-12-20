#!/bin/bash
# Install the tunedeck PC shrink encoder as a systemd user service.
#
# The phone (core shrink.py) sends downloads over 10 MB here to re-encode and
# encodes on its own whenever this does not answer. Run install.sh first (the
# venv). The firewall port comes from testsAndMisc:
#   sudo linux_configuration/features/setup_wireguard_ssh.sh allow-tunedeck-encoder
# Prints the token to paste into the app (Settings > PC encoder).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
readonly PYTHON="${TUNEDECK_VENV:-$SCRIPT_DIR/.venv}/bin/python"
readonly UNIT_DIR="$HOME/.config/systemd/user"
readonly UNIT=tunedeck-encoder.service

die() {
    echo "install_encoder.sh: $*" >&2
    exit 1
}

main() {
    [[ "$(id -u)" -ne 0 ]] || die "do not run as root; this is a per-user service"
    [[ -x "$PYTHON" ]] || die "no venv at $PYTHON: run install.sh first"
    command -v ffmpeg >/dev/null || die "ffmpeg is not installed"
    mkdir -p "$UNIT_DIR"
    sed -e "s|@DESKTOP_DIR@|$SCRIPT_DIR|g" -e "s|@PYTHON@|$PYTHON|g" \
        "$SCRIPT_DIR/systemd/$UNIT" >"$UNIT_DIR/$UNIT"
    systemctl --user daemon-reload
    systemctl --user enable --now "$UNIT"
    systemctl --user restart "$UNIT"
    local token="$HOME/.local/state/tunedeck/encode_token" tick
    for ((tick = 0; tick < 50; tick++)); do
        [[ -s "$token" ]] && break
        sleep 0.1
    done
    [[ -s "$token" ]] || die "the service did not start: journalctl --user -u $UNIT"
    echo "Running. In the app: http://<this PC's LAN address>:8779, token: $(<"$token")"
}

main "$@"

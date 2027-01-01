#!/bin/bash
# Install the tunedeck desktop wrapper into a private venv (desktop/.venv).
#
# Per-user only: never run with sudo and never installs anything system-wide.
# No yt-dlp: the wrapper fetches it at launch. It uses deno or node from PATH.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
readonly VENV_DIR="${TUNEDECK_VENV:-$SCRIPT_DIR/.venv}"
readonly CORE_DIR="$SCRIPT_DIR/../core"

die() {
    echo "install.sh: $*" >&2
    exit 1
}

# Newest python3.N on PATH (kuhy's rule: one Python, always the newest).
newest_python() {
    local best
    best="$(compgen -c python3. | grep -E '^python3\.[0-9]+$' |
        sort -u -t. -k2,2n | tail -n 1 || true)"
    [[ -n "$best" ]] || die "no python3.N interpreter on PATH"
    command -v "$best"
}

main() {
    [[ "$(id -u)" -ne 0 ]] || die "do not run as root; this is a per-user install"
    local python
    python="$(newest_python)"
    echo "Using $("$python" --version) at $python"

    if [[ ! -x "$VENV_DIR/bin/python" ]]; then
        "$python" -m venv "$VENV_DIR"
    fi
    "$VENV_DIR/bin/python" -m pip install --quiet --upgrade pip
    "$VENV_DIR/bin/python" -m pip install --quiet -r "$SCRIPT_DIR/requirements.txt"

    # Core keeps its exact-pinned runtime closure in requirements.txt; install
    # it editable so the launcher always runs the working tree's core.
    [[ -f "$CORE_DIR/pyproject.toml" ]] || die "core/ has no pyproject.toml yet"
    "$VENV_DIR/bin/python" -m pip install --quiet -r "$CORE_DIR/requirements.txt"
    "$VENV_DIR/bin/python" -m pip install --quiet -e "$CORE_DIR"
    echo "Installed. Launch with: $SCRIPT_DIR/bin/tunedeck"
}

main "$@"

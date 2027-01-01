#!/bin/bash
# Install whatever tunedeck's desktop app still needs, then start it.
#
# The first run sets up the Python venv, the pinned Flutter SDK, the web build
# and the command names below. Later runs redo only what changed, so the names
# double as the everyday launcher. Per-user, except for missing system packages
# (Arch only), which pacman installs through sudo.
#
# Desktop plays podcasts (RSS) and local files only: YouTube stays off here on
# purpose (DOCS-spec.md, Q16 = a).
#
# Usage: ./run.sh [--install-only]     (or any name in NAMES, from anywhere)
set -euo pipefail

# The names are symlinks to this file, so resolve them to find the repo.
REPO="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
readonly REPO
readonly NAMES=(tunedeck tune-deck youtube ytmusic music youtube-music yt-music)
readonly BIN_DIR="$HOME/.local/bin"
readonly VENV="$REPO/desktop/.venv"
readonly VENV_STAMP="$VENV/.run-sh-stamp"
readonly WEB_STAMP="$REPO/build/web/.run-sh-stamp"
export FVM_CACHE_PATH="${FVM_CACHE_PATH:-$HOME/sdk/fvm}"

log() { echo "==> $*"; }

die() {
    echo "run.sh: $*" >&2
    exit 1
}

have() { command -v "$1" >/dev/null 2>&1; }

have_browser() {
    # Same list as find_browser in desktop/bin/tunedeck.
    local name
    for name in "${TUNEDECK_BROWSER:-chromium}" google-chrome-stable \
        google-chrome thorium-browser /opt/thorium-browser/thorium-browser; do
        have "$name" && return
    done
    return 1
}

install_system_packages() {
    local missing=()
    have git || missing+=(git)
    have pgrep || missing+=(procps-ng)
    grep -qE '^python3\.[0-9]+$' <<<"$(compgen -c python3.)" || missing+=(python)
    have_browser || missing+=(chromium)
    ((${#missing[@]})) || return 0
    have pacman || die "please install these first: ${missing[*]}"
    log "Installing system packages: ${missing[*]}"
    sudo pacman -S --needed "${missing[@]}"
}

# True when <stamp> is missing or any of the given paths is newer than it.
# Generated directories are skipped: building must not look like a change.
stale() {
    local stamp="$1"
    shift
    [[ -f "$stamp" ]] || return 0
    [[ -n "$(find "$@" \( -name build -o -name .dart_tool -o -name test \
        -o -name coverage \) -prune -o -newer "$stamp" -print -quit)" ]]
}

install_python_deps() {
    stale "$VENV_STAMP" "$REPO/desktop/install.sh" \
        "$REPO/desktop/requirements.txt" "$REPO/core/requirements.txt" \
        "$REPO/core/pyproject.toml" || return 0
    log "Installing the Python packages"
    "$REPO/desktop/install.sh"
    touch "$VENV_STAMP"
}

# Put the Flutter version pinned in .fvmrc first on PATH. Another version would
# rewrite pubspec.lock (see scripts/ci_mirror.sh).
use_pinned_flutter() {
    local version sdk
    version="$(sed -n 's/.*"flutter": *"\([^"]*\)".*/\1/p' "$REPO/.fvmrc")"
    [[ -n "$version" ]] || die "no Flutter version in .fvmrc"
    sdk="${FVM_VERSIONS:-$FVM_CACHE_PATH/versions}/$version/bin"
    if [[ ! -x "$sdk/flutter" ]]; then
        have fvm || die "Flutter $version is missing; install fvm (https://fvm.app) and run this again"
        log "Installing Flutter $version"
        fvm install "$version"
        [[ -x "$sdk/flutter" ]] || die "fvm did not put Flutter in $sdk"
    fi
    export PATH="$sdk:$PATH"
}

build_web() {
    if [[ -f "$REPO/build/web/index.html" ]] && ! stale "$WEB_STAMP" \
        "$REPO/lib" "$REPO/packages" "$REPO/web" "$REPO/assets" \
        "$REPO/pubspec.yaml" "$REPO/pubspec.lock" "$REPO/.fvmrc"; then
        return
    fi
    use_pinned_flutter
    log "Building the app (takes a moment; only after a change)"
    (cd "$REPO" && flutter build web)
    touch "$WEB_STAMP"
}

# Never replaces a command that is not ours.
link_names() {
    local name link target="$REPO/run.sh"
    mkdir -p "$BIN_DIR"
    for name in "${NAMES[@]}"; do
        link="$BIN_DIR/$name"
        [[ "$(readlink -f "$link" || true)" == "$target" ]] && continue
        if [[ -e "$link" || -L "$link" ]]; then
            echo "run.sh: $link already exists, left alone" >&2
            continue
        fi
        ln -s "$target" "$link"
        log "Added the command: $name"
    done
    [[ ":$PATH:" == *":$BIN_DIR:"* ]] ||
        echo "run.sh: $BIN_DIR is not on PATH; add it to use the commands" >&2
}

main() {
    [[ "$(id -u)" -ne 0 ]] || die "do not run as root; it asks for sudo when needed"
    case "${1:-}" in
        "" | --install-only) ;;
        *) die "usage: run.sh [--install-only]" ;;
    esac
    install_system_packages
    install_python_deps
    build_web
    link_names
    [[ "${1:-}" == --install-only ]] && return
    exec "$REPO/desktop/bin/tunedeck"
}

main "$@"

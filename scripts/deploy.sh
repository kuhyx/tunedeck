#!/bin/bash

# ============================================================================
# deploy.sh — build the release APK and put it on kuhy's app store; the phone
# installs it from there on its own (phone_deploy.sh, kuhy 2026-12-22).
#
# A full run: icons-kept, publish, shrink-check. No phone has to be attached
# and nothing is installed over adb, so it checks no phone state.
# Stages (each callable alone: `deploy.sh --stage <name>`):
#   icons-kept    keep.xml still keeps drawable/audio_service_* (exit 50):
#                 publish builds and serves in one go, so this comes first
#   publish       release build onto the store's shelf, through phone_deploy
#   shrink-check  aapt2: the built APK has drawable/audio_service_* (exit 50)
#   health        by hand, once the phone has taken the build: package listed,
#                 launches and stays up 5 s with no crash/ANR, Library tab
#                 renders (exit 51); passive while tunedeck plays
#
# Env: ANDROID_SERIAL (default 23181JEGR08034; emulators refused),
#      AAPT2, DEPLOY_APK (shrink-check input), PHONE_DEPLOY.
# Exit: 0 ok | 2 usage | 30 no phone (health) | 50 icons | 51 health |
#       other phone_deploy.sh codes pass through (34 build, 48 store, ...)
# ============================================================================

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly ROOT
export ADB_SERIAL="${ANDROID_SERIAL:-23181JEGR08034}"
# A busy phone fails fast instead of eating the whole action budget.
export PHONE_LEASE_WAIT_SECS="${PHONE_LEASE_WAIT_SECS:-20}"
# One stable lease owner, always: a rerun after a failed run reuses its own
# lease instead of waiting out the dead pid's (phone_lease owner.py). Never
# the caller's todoimpl:* board owner: this is the sanctioned release path
# (kuhy, 2026-11-11: "YOU run the deploy"), guarded by shrink-check and
# refuse_if_playing, not an ad-hoc board test install.
export PHONE_LEASE_OWNER="deploy:tunedeck"
export JAVA_HOME=/usr/lib/jvm/java-21-openjdk
# Ship and systemd-run jobs start without the login env: apksigner lives here.
export ANDROID_HOME="${ANDROID_HOME:-$HOME/sdk/foss-android-sdk}"
readonly ALL_STAGES="icons-kept publish shrink-check health"
WORK="$(mktemp -d)"
readonly WORK

# shellcheck source=scripts/lib_deploy.sh
source "$ROOT/scripts/lib_deploy.sh"

cleanup() {
    [[ -f $WORK/vd.log ]] && "$PHONE_VD" stop >/dev/null 2>&1
    rm -rf "$WORK"
}
trap cleanup EXIT
# No silent exits: an unexpected non-zero command names itself (die/health_fail
# already print, and exit from inside a function, so they never reach here).
trap 'echo "deploy: unexpected failure (exit $?) at ${BASH_SOURCE[0]##*/}:$LINENO: $BASH_COMMAND" >&2' ERR

publish_stage() {
    ensure_signing
    log publish
    "$PHONE_DEPLOY" "$ROOT" --release
}

health_stage() {
    require_device
    run_health
}

run_stage() {
    case "$1" in
        icons-kept) icons_kept ;;
        publish) publish_stage ;;
        shrink-check) shrink_check "$BUILT_APK" ;;
        health) health_stage ;;
        *) die 2 "unknown stage '$1' (one of: $ALL_STAGES)" ;;
    esac
}

main() {
    [[ $ADB_SERIAL != emulator-* ]] || die 2 "emulator $ADB_SERIAL is never a deploy target"
    if [[ ${1:-} == --stage ]]; then
        run_stage "${2:?--stage needs one of: $ALL_STAGES}"
        return
    fi
    [[ $# == 0 ]] || die 2 "usage: deploy.sh [--stage <$ALL_STAGES>]"
    run_stage icons-kept
    run_stage publish
    run_stage shrink-check
    log "on the app store"
}

main "$@"

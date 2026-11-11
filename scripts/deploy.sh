#!/bin/bash

# ============================================================================
# deploy.sh — build the release APK and install it on the Pixel, for real.
#
# Stages, in order (each callable alone: `deploy.sh --stage <name>`):
#   device        pinned phone attached, else exit 30 at once
#   prep|dart|kotlin|assemble   phone_deploy's staged release build on the
#                 warm gradle daemon (`build` runs all four)
#   shrink-check  aapt2: the APK still has drawable/audio_service_* (exit 50)
#   install       adb install -r via phone_deploy (never uninstall / pm clear)
#   health        package listed, versionCode = built, launches and stays up
#                 5 s with no crash/ANR, Library tab renders (exit 51)
#
# A full run skips prep..install when the phone already runs these clean build
# inputs (stamp in ~/.local/state/tunedeck: hash of lib, android, core,
# packages, assets, pubspec), and always runs health. Never installs
# or relaunches while tunedeck is playing (exit 52).
#
# Env: ANDROID_SERIAL (default 23181JEGR08034; emulators refused),
#      AAPT2, DEPLOY_APK (shrink-check input), DEPLOY_STAMP.
# Exit: 0 ok | 2 usage | 30 no phone | 50 shrink | 51 health | 52 playing |
#       other phone_deploy.sh codes pass through (34 build, 35 install, ...)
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
readonly BUILD_STAGES=(prep dart kotlin assemble)
readonly ALL_STAGES="device ${BUILD_STAGES[*]} build shrink-check install health"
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

build_stage() {
    log "$1"
    local -a cmd=("$PHONE_DEPLOY" "$ROOT" --release --stage "$1")
    # prep's `flutter build --config-only` is the one uncapped step; the
    # gradle stages cap their own clients (the daemon lives in its own unit).
    if [[ $1 == prep ]]; then
        CAP_MEM=4G CAP_CPU_PCT=20 "$HOME/.claude/scripts/capped.sh" "${cmd[@]}"
    else
        "${cmd[@]}"
    fi
}

install_stage() {
    require_device
    refuse_if_playing
    local apk version
    apk="$(stage_apk)"
    version="$(apk_version "$apk")"
    log "install versionCode $version"
    INSTALL_SINCE="$(phone_time)"
    "$PHONE_DEPLOY" "$ROOT" --release --stage install
    : >"$WORK/vd.log"  # phone_deploy left a virtual display open
    INSTALL_LAUNCHED=1  # health reuses that fresh launch (same lease owner)
    write_stamp "$version"
}

health_stage() {
    require_device
    refuse_if_playing
    log "health"
    health_package
    health_version
    health_launch
    health_library
    health_alive_end
    log "health ok"
}

run_stage() {
    case "$1" in
        device) require_device ;;
        prep | dart | kotlin | assemble) require_device; ensure_signing; build_stage "$1" ;;
        build) require_device; ensure_signing; for s in "${BUILD_STAGES[@]}"; do build_stage "$s"; done ;;
        shrink-check) shrink_check "$(stage_apk)" ;;
        install) install_stage ;;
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
    require_device
    if up_to_date; then
        log "phone already runs these build inputs: build skipped"
    else
        refuse_if_playing  # before minutes of build, not only before install
        run_stage build
        run_stage shrink-check
        run_stage install
    fi
    run_stage health
}

main "$@"

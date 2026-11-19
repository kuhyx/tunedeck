#!/bin/bash

# ============================================================================
# Helpers for scripts/deploy.sh: device, skip stamp, playback guard, shrink
# check and the four-part health check. Sourced, never executed.
#
# The health check runs on the RELEASE app, which has no self-test bridge
# (SelfTestReceiver is debug-only) and uiautomator cannot see phone_vd's
# virtual display. So the Library proof is visual: the app opens on Home on
# its own virtual display, the Library tab is tapped, and the screenshot must
# show the nav indicator moved to Library and a non-blank content area.
# ============================================================================

readonly PKG="com.kuhy.tunedeck"
# shellcheck disable=SC2034  # used by deploy.sh
readonly PHONE_DEPLOY="$HOME/.claude/scripts/phone_deploy.sh"
readonly PHONE_VD="${PHONE_VD:-$HOME/.claude/scripts/phone_vd.sh}"
readonly AAPT2="${AAPT2:-$HOME/sdk/foss-android-sdk/build-tools/36.0.0/aapt2}"
readonly STAMP="${DEPLOY_STAMP:-${XDG_STATE_HOME:-$HOME/.local/state}/tunedeck/deploy.stamp}"
readonly ALIVE_SECS=5
# phone_vd's default display, 1080x2400/420 (411x914 dp). The Library tab is
# the 3rd of 6 equal NavigationBar slots; the bar is the bottom 80 dp.
readonly LIB_TAB_DP=(171 874)
readonly NAV_CROP="140x140+379+2224"   # px box around the Library tab icon
readonly BODY_CROP="1080x1700+0+250"   # px: app body between app bar and nav
# Measured: signed-in Library 0.11-0.22; sign-in gate 0.016 (png) / 0.031 (jpg).
readonly MIN_BODY_STDDEV="0.06"        # a sign-in gate, spinner or blank body is below
readonly LIB_WAIT_SECS=25

log() { printf "== deploy: %s (+%ss)\\n" "$1" "$SECONDS"; }
die() { printf 'deploy: %s\n' "$2" >&2; exit "$1"; }
adbs() { adb -s "$ADB_SERIAL" "$@"; }

# Exit 30 at once when the pinned phone is not attached; never wait for it.
require_device() {
    adb devices 2>/dev/null | grep -q "^${ADB_SERIAL}[[:space:]]*device$" \
        || die 30 "phone $ADB_SERIAL not attached (exit 30)"
}

# A fresh checkout (Ship's, a worktree) has no gitignored key.properties;
# link the shared one so the build is release-signed, never debug-signed.
ensure_signing() {
    local props="$ROOT/android/key.properties" shared="${DEPLOY_KEY_PROPS:-$HOME/.android/release/key.properties}"
    [[ -e $props ]] && return 0
    [[ -f $shared ]] || die 36 "no android/key.properties and no $shared (exit 36)"
    ln -s "$shared" "$props"
}

installed_version() {
    # Whole output first: an early-exiting grep under pipefail is a SIGPIPE failure.
    local dump
    dump="$(adbs shell dumpsys package "$PKG")" || return 1
    grep -m1 -o 'versionCode=[0-9]*' <<<"$dump" | cut -d= -f2
}

apk_version() {
    local dump
    dump="$("$AAPT2" dump badging "$1")" || die 34 "aapt2 badging failed on $1"
    grep -m1 -o "versionCode='[0-9]*'" <<<"$dump" | tr -dc '0-9'
}

stage_apk() {
    if [[ -n ${DEPLOY_APK:-} ]]; then printf '%s' "$DEPLOY_APK"; return; fi
    local env="$ROOT/build/phone_deploy_stage.env"
    [[ -f $env ]] || die 2 "no staged build ($env): run --stage build first"
    # shellcheck disable=SC1090  # written by phone_deploy with %q
    (source "$env" && printf '%s' "$ST_APK")
}

# What goes into the APK. A commit touching only scripts/, docs or tests
# leaves the installed build current, so the deploy skips straight to health.
readonly BUILD_INPUTS=(lib android core packages assets pubspec.yaml pubspec.lock)

# "<inputs hash> <serial>", or empty when an input is dirty (never skips).
build_key() {
    [[ -z $(git -C "$ROOT" status --porcelain -- "${BUILD_INPUTS[@]}") ]] || return 0
    local hash
    hash="$(git -C "$ROOT" ls-tree -r HEAD -- "${BUILD_INPUTS[@]}" | sha1sum | cut -d' ' -f1)"
    printf '%s %s' "$hash" "$ADB_SERIAL"
}

write_stamp() {
    local key
    key="$(build_key)"
    mkdir -p "$(dirname "$STAMP")"
    # A dirty build records no key, so the next run rebuilds.
    printf '%s %s\n' "${key:-dirty $ADB_SERIAL}" "$1" >"$STAMP"
}

stamp_version() { [[ -f $STAMP ]] && awk '{print $3}' "$STAMP"; }

# Up to date: same clean build inputs on the same phone, and the phone still runs the
# versionCode that build installed.
up_to_date() {
    local key installed
    key="$(build_key)"
    [[ -n $key && -f $STAMP ]] || return 1
    [[ "$(awk '{print $1" "$2}' "$STAMP")" == "$key" ]] || return 1
    installed="$(installed_version)"
    [[ -n $installed && $installed == "$(stamp_version)" ]]
}

# install -r and the health launch both kill a running tunedeck: never while
# it plays (kuhy's workout music). Exit 52; rerun when playback stops.
# 0 when tunedeck's media session is PLAYING.
is_playing() {
    local dump
    dump="$(adbs shell dumpsys media_session)" || die 52 "media_session unreadable (exit 52)"
    awk -v pkg="package=$PKG" '
        /package=/ { cur = index($0, pkg) > 0 }
        cur && /state=PlaybackState \{state=(3|PLAYING)/ { found = 1 }
        END { exit !found }' <<<"$dump"
}

refuse_if_playing() {
    if is_playing; then
        die 52 "tunedeck is playing; not interrupting it (exit 52, rerun later)"
    fi
}

# The health check. While tunedeck plays (only reachable when nothing was
# installed: install refuses first) it runs passively: the playing app is the
# launch proof, so no force-stop, relaunch or Library tap, just package,
# version, the same pid for ALIVE_SECS and no crash or ANR in that window.
run_health() {
    if is_playing; then
        log "health (passive: tunedeck is playing, not relaunching it)"
        health_package
        health_version
        HEALTH_SINCE="$(phone_time)"
        HEALTH_PID="$(app_pid)"
        HEALTH_T0=$SECONDS
        [[ -n $HEALTH_PID ]] || health_fail 3/launch "playing but no $PKG process"
        health_alive_end
        log "health ok (passive, Library not re-checked)"
        return 0
    fi
    log "health"
    health_package
    health_version
    health_launch
    health_library
    health_alive_end
    log "health ok"
}

shrink_check() {
    local apk="$1"
    [[ -f $apk ]] || die 34 "no APK at $apk"
    local dump
    dump="$("$AAPT2" dump resources "$apk")" || die 50 "aapt2 could not read $apk (exit 50)"
    grep -q 'drawable/audio_service_' <<<"$dump" \
        || die 50 "release shrink stripped drawable/audio_service_*: not installing (exit 50)"
    log "shrink-check ok"
}

health_fail() { die 51 "health check $1 failed: $2 (exit 51)"; }

health_package() {
    local listed
    listed="$(adbs shell pm list packages "$PKG" | tr -d '\r')"
    grep -qx "package:$PKG" <<<"$listed" \
        || health_fail 1/package "$PKG not installed"
}

health_version() {
    local want got
    want="$(stamp_version)"
    got="$(installed_version)"
    [[ -n $want && $got == "$want" ]] || health_fail 2/version "installed $got, built ${want:-none}"
}

# Fresh start on this session's virtual display, then alive for ALIVE_SECS
# with no crash or ANR logged since the launch.
# Fresh start on this session's virtual display. The 5 s alive window runs
# while health_library works; health_alive_end closes it.
# Empty when the app is not running: pidof exits 1 then, which under
# pipefail + set -e used to kill the health check with no message.
app_pid() { { adbs shell pidof "$PKG" || true; } | tr -d '\r'; }

phone_time() { adbs shell "date +'%m-%d %H:%M:%S.000'" | tr -d '\r'; }

health_launch() {
    HEALTH_PID="$(app_pid)"
    # Right after install, phone_deploy has just launched the new build on
    # this owner's virtual display: reuse it (logs since before install)
    # instead of a second stop + start (~5 s).
    if [[ ${INSTALL_LAUNCHED:-0} == 1 && -n $HEALTH_PID ]] && "$PHONE_VD" id >/dev/null 2>&1; then
        HEALTH_SINCE="$INSTALL_SINCE"
    else
        HEALTH_SINCE="$(phone_time)"
        adbs shell am force-stop "$PKG"
        "$PHONE_VD" start "$PKG" >"$WORK/vd.log" 2>&1 \
            || health_fail 3/launch "phone_vd start: $(tail -n 2 "$WORK/vd.log")"
        HEALTH_PID="$(app_pid)"
    fi
    HEALTH_T0=$SECONDS
    [[ -n $HEALTH_PID ]] || health_fail 3/launch "no $PKG process after start"
}

# Same pid ALIVE_SECS after launch, and no crash or ANR logged since. Logs are
# read whole: `logcat | grep -q` under pipefail reads a match as a failure.
health_alive_end() {
    local left=$((ALIVE_SECS - (SECONDS - HEALTH_T0))) pid2 crash anr
    (( left > 0 )) && sleep "$left"
    pid2="$(app_pid)"
    [[ $HEALTH_PID == "$pid2" ]] || health_fail 3/alive "pid '$HEALTH_PID' -> '$pid2'"
    crash="$(adbs logcat -d -b crash -T "$HEALTH_SINCE")"
    if grep -q "Process: $PKG" <<<"$crash"; then
        health_fail 3/crash "crash buffer: $(head -n 5 <<<"$crash")"
    fi
    anr="$(adbs logcat -d -b main,system,events -T "$HEALTH_SINCE")"
    if grep -Eq "ANR in $PKG|am_anr.*$PKG" <<<"$anr"; then
        health_fail 3/anr "ANR logged for $PKG"
    fi
}

stddev() { magick "$1" -crop "$2" -colorspace gray -format '%[fx:standard_deviation]' info:; }

# library_shown <home.png> <library.png>: 0 when the Library nav slot changed
# from the Home shot and the body is not blank (a sign-in gate or spinner is).
# Prints "<nav diff px> <body stddev>" for the log.
library_shown() {
    local diff sd
    diff="$(compare -metric AE -fuzz 10% <(magick "$1" -crop "$NAV_CROP" png:-) \
        <(magick "$2" -crop "$NAV_CROP" png:-) null: 2>&1 || true)"
    diff="${diff%% *}"
    sd="$(stddev "$2" "$BODY_CROP")"
    printf '%s %s\n' "$diff" "$sd"
    [[ $diff != 0 ]] && awk -v s="$sd" -v m="$MIN_BODY_STDDEV" 'BEGIN { exit !(s > m) }'
}

# Tap Library; pass once library_shown holds, else fail after LIB_WAIT_SECS.
health_library() {
    local home="$WORK/home.png" lib="$WORK/library.png" waited=0 stats=""
    mkdir -p "$ROOT/build"  # a fresh checkout on the skip path has none
    "$PHONE_VD" shot "$home" >/dev/null || health_fail 4/library "screenshot failed"
    "$PHONE_VD" tap "${LIB_TAB_DP[@]}" >/dev/null || health_fail 4/library "tap failed"
    while (( waited < LIB_WAIT_SECS )); do
        sleep 1
        waited=$((waited + 1))
        "$PHONE_VD" shot "$lib" >/dev/null || continue
        if stats="$(library_shown "$home" "$lib")"; then
            cp "$lib" "$ROOT/build/deploy_library.png"
            log "library ok (nav diff, body stddev: $stats) -> build/deploy_library.png"
            return 0
        fi
    done
    # One retry on a fresh display: a black or stale virtual-display frame
    # (many sessions share the phone) is not an app failure.
    if [[ ${LIBRARY_RETRIED:-0} == 0 ]]; then
        LIBRARY_RETRIED=1
        log "library not shown (${stats:-no frame}): retrying on a fresh display"
        INSTALL_LAUNCHED=0
        health_launch
        health_library
        return
    fi
    cp "$lib" "$ROOT/build/deploy_library.png" 2>/dev/null || true
    health_fail 4/library "nav diff, body stddev: ${stats:-?} after ${LIB_WAIT_SECS}s"
}

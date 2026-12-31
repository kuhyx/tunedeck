#!/bin/bash

# ============================================================================
# Helpers for scripts/deploy.sh: device, playback state, the icon checks and
# the four-part health check. Sourced, never executed.
#
# The health check runs on the RELEASE app, which has no self-test bridge
# (SelfTestReceiver is debug-only) and uiautomator cannot see phone_vd's
# virtual display. So the Library proof is visual: the app opens on Home on
# its own virtual display, the Library tab is tapped, and the screenshot must
# show the nav indicator moved to Library and a non-blank content area.
# ============================================================================

readonly PKG="com.kuhy.tunedeck"
# shellcheck disable=SC2034  # used by deploy.sh
readonly PHONE_DEPLOY="${PHONE_DEPLOY:-$HOME/.claude/scripts/phone_deploy.sh}"
readonly PHONE_VD="${PHONE_VD:-$HOME/.claude/scripts/phone_vd.sh}"
readonly AAPT2="${AAPT2:-$HOME/sdk/foss-android-sdk/build-tools/36.0.0/aapt2}"
readonly BUILT_APK="${DEPLOY_APK:-$ROOT/build/app/outputs/flutter-apk/app-release.apk}"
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
    local props="${DEPLOY_PROPS_LINK:-$ROOT/android/key.properties}" shared="${DEPLOY_KEY_PROPS:-$HOME/.android/release/key.properties}"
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

# The health launch kills a running tunedeck: never while it plays (kuhy's
# workout music), so run_health goes passive then.
# 0 when tunedeck's media session is PLAYING.
is_playing() {
    local dump
    dump="$(adbs shell dumpsys media_session)" || die 52 "media_session unreadable (exit 52)"
    awk -v pkg="package=$PKG" '
        /package=/ { cur = index($0, pkg) > 0 }
        cur && /state=PlaybackState \{state=(3|PLAYING)/ { found = 1 }
        END { exit !found }' <<<"$dump"
}

# The health check. While tunedeck plays it runs passively: the playing app is the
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

# publish builds and serves in one go, so the rule that keeps the notification
# icons is checked in the source before it.
icons_kept() {
    grep -q 'tools:keep="@drawable/audio_service_\*[",]' "${DEPLOY_KEEP_XML:-$ROOT/android/app/src/main/res/raw/keep.xml}" \
        || die 50 "keep.xml no longer keeps drawable/audio_service_*: not publishing (exit 50)"
    log "icons-kept ok"
}

shrink_check() {
    local apk="$1"
    [[ -f $apk ]] || die 34 "no APK at $apk"
    local dump
    dump="$("$AAPT2" dump resources "$apk")" || die 50 "aapt2 could not read $apk (exit 50)"
    grep -q 'drawable/audio_service_' <<<"$dump" \
        || die 50 "release shrink stripped drawable/audio_service_*: the build on the app store is broken, fix it and deploy again (exit 50)"
    log "shrink-check ok"
}

# shellcheck source=scripts/lib_deploy_health.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib_deploy_health.sh"

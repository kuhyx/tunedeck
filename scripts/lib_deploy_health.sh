#!/bin/bash
# The four-part health check for scripts/deploy.sh (package, version, launch
# + alive, Library shown). Sourced by lib_deploy.sh, never executed; uses its
# PKG, PHONE_VD, ALIVE_SECS, crop boxes, log, die and adbs.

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

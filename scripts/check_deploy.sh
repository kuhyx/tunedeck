#!/bin/bash

# ============================================================================
# Offline checks of scripts/deploy.sh: its guards, its order and its health
# check. Needs no device and builds nothing.
#
#   C1  an absent serial fails the health check at once (30, < 3 s)
#   C7  a release APK whose audio_service icons were shrunk away fails the
#       shrink-check (exit 50); without the keep rule nothing is published
#   --  a full run publishes once, with no phone attached
#   --  an emulator serial is refused (exit 2)
#
# Usage: scripts/check_deploy.sh   Exit: 0 pass | 1 a check failed
# ============================================================================

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly ROOT
readonly DEPLOY="$ROOT/scripts/deploy.sh"
TMP="$(mktemp -d)"
readonly TMP
trap 'rm -rf "$TMP"' EXIT
failed=0

pass() { printf 'ok   %s\n' "$1"; }
fail() { printf 'FAIL %s\n' "$1"; failed=1; }

# expect <name> <code> <cmd...>: the command must exit with <code>.
expect() {
    local name="$1" want="$2" got=0
    shift 2
    "$@" >"$TMP/out" 2>&1 || got=$?
    if [[ $got == "$want" ]]; then pass "$name"; else fail "$name: exit $got, want $want: $(tail -n 3 "$TMP/out")"; fi
}

check_absent_phone() {
    local start=$SECONDS
    expect "C1 absent serial exits 30" 30 env ANDROID_SERIAL=NOSUCHSERIAL0 "$DEPLOY" --stage health
    (( SECONDS - start < 3 )) || fail "C1 took $((SECONDS - start)) s"
}

check_shrunk_apk() {
    # A stub aapt2 that lists resources without any audio_service_ drawable.
    printf '#!/bin/bash\necho "      resource 0x7f080001 drawable/ic_launcher"\n' >"$TMP/aapt2"
    chmod +x "$TMP/aapt2"
    : >"$TMP/app-release.apk"
    expect "C7 stripped icons abort (50)" 50 env AAPT2="$TMP/aapt2" \
        DEPLOY_APK="$TMP/app-release.apk" "$DEPLOY" --stage shrink-check
    # The same stub with the icons present passes.
    printf '#!/bin/bash\necho "      resource 0x7f080002 drawable/audio_service_play_arrow"\n' >"$TMP/aapt2"
    expect "C7 icons present pass" 0 env AAPT2="$TMP/aapt2" \
        DEPLOY_APK="$TMP/app-release.apk" "$DEPLOY" --stage shrink-check
    # A real dump is long: the match comes early and aapt2 keeps writing, so a
    # `aapt2 | grep -q` under pipefail dies of SIGPIPE (false exit 50).
    printf '#!/bin/bash\necho "drawable/audio_service_pause"\nseq 1 200000\n' >"$TMP/aapt2"
    expect "C7 long dump with icons passes" 0 env AAPT2="$TMP/aapt2" \
        DEPLOY_APK="$TMP/app-release.apk" "$DEPLOY" --stage shrink-check
}

check_emulator_refused() {
    expect "emulator serial refused" 2 env ANDROID_SERIAL=emulator-5554 "$DEPLOY"
}

# is_playing against dumpsys media_session fixtures (no phone).
check_playing_guard() {
    local name state want got
    for case in "tunedeck PLAYING(3) 0" "tunedeck 3 0" "tunedeck PAUSED(2) 1" "other PLAYING(3) 1"; do
        read -r name state want <<<"$case"
        {
            printf '  tunedeck com.kuhy.tunedeck/media\n    package=com.kuhy.tunedeck\n'
            [[ $name == tunedeck ]] && s1="$state" || s1="PAUSED(2)"
            printf '    state=PlaybackState {state=%s, position=0}\n' "$s1"
            printf '  other com.example/media\n    package=com.example.player\n'
            [[ $name == other ]] && s2="$state" || s2="NONE(0)"
            printf '    state=PlaybackState {state=%s, position=0}\n' "$s2"
        } >"$TMP/media.txt"
        got=0
        # shellcheck disable=SC2016  # expands in the inner bash
        env ROOT="$ROOT" ADB_SERIAL=X F="$TMP/media.txt" bash -c \
            'source "$1"; adbs() { cat "$F"; }; is_playing' _ "$ROOT/scripts/lib_deploy.sh" \
            >/dev/null 2>&1 || got=$?
        if [[ $got == "$want" ]]; then pass "playing guard: $name $state -> $want"
        else fail "playing guard: $name $state -> $got, want $want"; fi
    done
}

# R8 (~28 s) reruns whenever merged resources change. A per-commit resValue
# (the git sha) made every commit, even a Dart-only one, pay for it.
check_no_per_commit_resources() {
    local gradle="$ROOT/android/app/build.gradle.kts"
    if grep -Eq '^\s*resValue\(' "$gradle"; then
        fail "C9 build.gradle.kts sets a resValue: every commit reruns R8"
    else
        pass "C9 no per-commit resValue (R8 stays cached)"
    fi
}

# Draws a phone screenshot: the Library tab lit or not, over a grid of covers
# or the nearly blank sign-in gate.
draw_shot() {
    local -a body=(-fill '#1c1c1c' -draw 'rectangle 200,900 880,1000')
    [[ $3 != covers ]] || body=(-fill '#d0d0d0' -draw 'rectangle 40,300 520,1000'
        -fill '#808080' -draw 'rectangle 560,1040 1040,1740')
    magick -size 1080x2400 'xc:#101010' "${body[@]}" -fill "$2" -draw 'circle 449,2294 449,2324' "$1"
}

# The Library proof on drawn screenshots: a signed-in Library grid passes; the
# signed-out sign-in gate (what an account-less slot shows) and an untapped
# Home screen fail.
check_library_classifier() {
    local fx="$TMP" name home lib want got
    draw_shot "$fx/home.png" '#505050' covers
    draw_shot "$fx/library.png" '#ffffff' covers
    draw_shot "$fx/gate.png" '#ffffff' gate
    for case in "signed-in home.png library.png 0" "sign-in-gate home.png gate.png 1" \
        "tab-not-switched home.png home.png 1"; do
        read -r name home lib want <<<"$case"
        got=0
        # shellcheck disable=SC2016  # expands in the inner bash
        env ROOT="$ROOT" ADB_SERIAL=X bash -c 'source "$1"; library_shown "$2" "$3"' _ \
            "$ROOT/scripts/lib_deploy.sh" "$fx/$home" "$fx/$lib" >/dev/null 2>&1 || got=$?
        if [[ $got == "$want" ]]; then pass "C5 library proof: $name -> $want"
        else fail "C5 library proof: $name -> $got, want $want"; fi
    done
}

# health_launch with the app NOT running (pidof exits 1): it must fall through
# to starting the app, never die silently under pipefail (coordinator, 2026-11-11).
check_health_launch_not_running() {
    local got=0 out
    local vd="$TMP/vd.sh"
    rm -f "$TMP/started"
    printf '#!/bin/bash\ntouch %s/started\n' "$TMP" >"$vd" && chmod +x "$vd"
    # shellcheck disable=SC2016  # expands in the inner bash
    out="$(env ROOT="$ROOT" ADB_SERIAL=X PHONE_VD="$vd" TMP="$TMP" bash -c '
        set -euo pipefail
        source "$1"; WORK="$TMP"
        adbs() { case "$1$2" in shellpidof) [[ -f $TMP/started ]] && echo 4242 || return 1 ;; *) echo "01-01 00:00:00.000" ;; esac; }
        health_launch
        echo "pid=$HEALTH_PID"' _ "$ROOT/scripts/lib_deploy.sh" 2>&1)" || got=$?
    if [[ $got == 0 && $out == *pid=4242* ]]; then pass "health_launch starts a stopped app"
    else fail "health_launch with app stopped: exit $got: $out"; fi
}

# An unexpected failing command must print where it failed, never exit silent.
check_no_silent_exit() {
    if grep -q "^trap 'echo \"deploy: unexpected failure" "$DEPLOY"; then pass "deploy.sh has an ERR trap"
    else fail "deploy.sh has no ERR trap"; fi
}

# Resource shrinking makes R8 rerun (~25 s) on every versionCode bump; kuhy
# turned it off (2026-11-11) for the under-60 s deploy. The icon keep stays.
check_resource_shrinking_off() {
    local gradle="$ROOT/android/app/build.gradle.kts"
    if grep -Eq '^\s*isShrinkResources\s*=\s*false' "$gradle"; then pass "C9 release resource shrinking is off"
    else fail "C9 release build still shrinks resources"; fi
}

# Health while kuhy plays music must pass passively (package, version, same
# pid, no crash or ANR) and never force-stop or relaunch the app.
check_health_while_playing() {
    local got=0 out
    local vd="$TMP/vd_play.sh"
    rm -f "$TMP/stopped" "$TMP/vd_used"
    printf '#!/bin/bash\ntouch %s/vd_used\n' "$TMP" >"$vd" && chmod +x "$vd"
    printf '#!/bin/bash\necho "package: name=x versionCode=%s"\n' "'42'" >"$TMP/aapt2_v" && chmod +x "$TMP/aapt2_v"
    printf '    package=com.kuhy.tunedeck\n    state=PlaybackState {state=PLAYING(3), position=9}\n' \
        >"$TMP/media_play.txt"
    # shellcheck disable=SC2016  # expands in the inner bash
    out="$(env ROOT="$ROOT" ADB_SERIAL=X PHONE_VD="$vd" TMP="$TMP" AAPT2="$TMP/aapt2_v" bash -c '
        set -euo pipefail
        source "$1"; WORK="$TMP"
        adbs() {
            case "$*" in
                "shell dumpsys media_session") cat "$TMP/media_play.txt" ;;
                "shell pm list packages"*) echo "package:$PKG" ;;
                "shell dumpsys package"*) echo "versionCode=42 minSdk=24" ;;
                "shell pidof"*) echo 4242 ;;
                "shell am force-stop"*) touch "$TMP/stopped" ;;
                logcat*) : ;;
                *) echo "01-01 00:00:00.000" ;;
            esac
        }
        run_health' _ "$ROOT/scripts/lib_deploy.sh" 2>&1)" || got=$?
    if [[ $got == 0 && $out == *"health ok"* && ! -e $TMP/stopped && ! -e $TMP/vd_used ]]; then
        pass "health while playing passes without stopping the app"
    else
        fail "health while playing: exit $got, stopped=$([[ -e $TMP/stopped ]] && echo y || echo n), vd=$([[ -e $TMP/vd_used ]] && echo y || echo n): $(tail -n 2 <<<"$out")"
    fi
}

# A full run with stubs for the installer and aapt2, and no phone: it publishes
# once, then reads the built APK. Without the keep rule it never publishes.
check_full_run() {
    printf '#!/bin/bash\necho "$*" >>%s/published\n' "$TMP" >"$TMP/pd.sh"
    printf '#!/bin/bash\necho "drawable/audio_service_pause"\n' >"$TMP/aapt2"
    chmod +x "$TMP/pd.sh" "$TMP/aapt2"
    : >"$TMP/app-release.apk"
    local -a run=(env ANDROID_SERIAL=NOSUCHSERIAL0 PHONE_DEPLOY="$TMP/pd.sh" AAPT2="$TMP/aapt2"
        DEPLOY_APK="$TMP/app-release.apk" DEPLOY_KEY_PROPS="$TMP/app-release.apk"
        DEPLOY_PROPS_LINK="$TMP/key.properties")
    rm -f "$TMP/published"
    expect "full run without a phone" 0 "${run[@]}" "$DEPLOY"
    if [[ $(cat "$TMP/published" 2>/dev/null) == "$ROOT --release" ]]; then pass "it publishes once"
    else fail "published: $(cat "$TMP/published" 2>&1)"; fi
    rm -f "$TMP/published"
    echo '<resources />' >"$TMP/keep.xml"
    expect "no keep rule aborts (50)" 50 "${run[@]}" DEPLOY_KEEP_XML="$TMP/keep.xml" "$DEPLOY"
    [[ ! -e $TMP/published ]] || fail "published without the keep rule"
}

check_absent_phone
check_full_run
check_resource_shrinking_off
check_no_silent_exit
check_health_launch_not_running
check_library_classifier
check_no_per_commit_resources
check_playing_guard
check_health_while_playing
check_shrunk_apk
check_emulator_refused
exit "$failed"

# shellcheck shell=bash
# Shared helpers for the adb-driven device checks (check_android_host.sh,
# check_android_e2e.sh): the debug SelfTestReceiver bridge and failure exits.
# Sourced, never run. Callers set `set -euo pipefail` themselves.

readonly SERIAL="${ANDROID_SERIAL:-emulator-5584}"
# TUNEDECK_PKG: a slot build (com.kuhy.slotN) of the debug APK; its classes
# keep the com.kuhy.tunedeck namespace, hence the full receiver class name.
readonly PKG="${TUNEDECK_PKG:-com.kuhy.tunedeck}"
readonly RECEIVER="$PKG/com.kuhy.tunedeck.SelfTestReceiver"
readonly POLL_S="${POLL_S:-50}"

adb_() { adb -s "$SERIAL" "$@"; }

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

require_tools() {
    local tool
    for tool in adb jq gh; do
        command -v "$tool" >/dev/null 2>&1 || {
            echo "error: $tool not installed" >&2
            exit 2
        }
    done
    adb_ get-state >/dev/null 2>&1 || {
        echo "error: $SERIAL not attached" >&2
        exit 2
    }
    adb_ shell pm path "$PKG" >/dev/null 2>&1 || fail "$PKG not installed on $SERIAL"
}

# selftest <method> <params-json> <name> [probe] [ui]: run one call in-app
# and print the receiver's JSON report. Core calls (ui=false) report
# {result, warnings, probe?}; ui=true goes to the running Flutter UI
# (lib/app/selftest.dart) and reports its player-state JSON.
selftest() {
    local method="$1" params="$2" name="$3" probe="${4:-false}" ui="${5:-false}"
    local file="files/selftest/$name.json" waited=0 out
    adb_ shell run-as "$PKG" rm -f "$file" >/dev/null 2>&1 || true
    adb_ shell am broadcast --include-stopped-packages -n "$RECEIVER" \
        --es method "$method" --es params "'$params'" --es out "$name" \
        --ez probe "$probe" --ez ui "$ui" >/dev/null
    while ((waited < POLL_S)); do
        if out="$(adb_ shell run-as "$PKG" cat "$file" 2>/dev/null)" \
            && jq -e . >/dev/null 2>&1 <<<"$out"; then
            printf '%s\n' "$out"
            return 0
        fi
        sleep 1
        waited=$((waited + 1))
    done
    fail "$method: no report after ${POLL_S}s"
}

no_error() {
    local report="$1" what="$2"
    if jq -e '.result.error' >/dev/null <<<"$report"; then
        fail "$what returned $(jq -c '.result.error' <<<"$report")"
    fi
}

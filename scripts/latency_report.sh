#!/bin/bash

# ============================================================================
# latency_report.sh — tap-to-audible latency per source, from the app's log.
#
# The app appends one JSON line per play (side "app": video_id, source =
# local|prefetched|innertube|ytdlp, trigger, resolve_ms, ready_ms, play_ms)
# and per extraction (side "core": path, ms, ok/error) to files/latency.jsonl
# (also logcat tag `tunedeck.latency`). This pulls the file with
# `adb exec-out run-as <pkg> cat ...` and prints count / p50 / p90 per source.
#
# Criteria (user targets, trigger "tap" only): cold (innertube+ytdlp) p50 <
# 1000 ms, prefetched p50 < 300 ms, local p50 < 100 ms. A source with no
# samples is "n/a" and does not fail (use --strict to fail it).
#
# The log has two copies: the private files/ one (read with `run-as`, debug
# builds only) and /sdcard/Android/data/<pkg>/files/ (readable on a release
# build too); the script tries run-as first, then the external copy.
#
# Usage: scripts/latency_report.sh [-s serial] [-f file.jsonl] [--since MS]
#                                  [--clear] [--strict]
#   -s serial   adb device (default: $ANDROID_SERIAL or the only device)
#   -f file     read a pulled file instead of using adb
#   --since MS  only records with t >= MS (epoch milliseconds)
#   --clear     empty the log on the device, then exit
# Needs: adb (unless -f), jq. Exit: 0 criteria met | 1 unmet | 2 no data/usage.
# ============================================================================

set -euo pipefail

readonly PKG="com.kuhy.tunedeck"
readonly LOG="files/latency.jsonl"
readonly EXTERNAL_LOG="/sdcard/Android/data/$PKG/files/latency.jsonl"
readonly COLD_MS=1000
readonly PREFETCHED_MS=300
readonly LOCAL_MS=100

serial="${ANDROID_SERIAL:-}"
file=""
since=0
clear=0
strict=0

usage() {
    sed -n '3,27p' "$0" | sed 's/^# \{0,1\}//'
    exit 2
}

while (($#)); do
    case "$1" in
        -s) serial="${2:?-s needs a serial}"; shift 2 ;;
        -f) file="${2:?-f needs a file}"; shift 2 ;;
        --since) since="${2:?--since needs epoch ms}"; shift 2 ;;
        --clear) clear=1; shift ;;
        --strict) strict=1; shift ;;
        -h | --help) usage ;;
        *) echo "error: unknown argument $1" >&2; usage ;;
    esac
done

command -v jq >/dev/null 2>&1 || { echo "error: jq not installed" >&2; exit 2; }

adb_() {
    if [[ -n "$serial" ]]; then adb -s "$serial" "$@"; else adb "$@"; fi
}

pull_log() {
    local out
    command -v adb >/dev/null 2>&1 || { echo "error: adb not installed" >&2; exit 2; }
    # exec-out exits 0 even when run-as refuses (release build) and prints the
    # refusal on stdout, so only a JSON first line counts as the log.
    if out="$(adb_ exec-out run-as "$PKG" cat "$LOG" 2>/dev/null)" && [[ "$out" == "{"* ]]; then
        printf '%s\n' "$out"
    elif out="$(adb_ exec-out cat "$EXTERNAL_LOG" 2>&1)" && ! grep -q 'No such file' <<<"$out"; then
        printf '%s\n' "$out"
    else
        echo "error: no latency log on the device (run-as refused or file missing:" \
            "$PKG release build? try: adb logcat -s tunedeck.latency): $out" >&2
        exit 2
    fi
}

if ((clear)); then
    adb_ shell "run-as $PKG sh -c ': > $LOG'" 2>/dev/null || true
    adb_ shell ": > $EXTERNAL_LOG" 2>/dev/null || true
    echo "cleared $LOG"
    exit 0
fi

records="$(mktemp)"
trap 'rm -f "$records"' EXIT
if [[ -n "$file" ]]; then cat "$file"; else pull_log; fi \
    | jq -c --argjson since "$since" 'select(type == "object" and (.t // 0) >= $since)' \
        2>/dev/null >"$records" || true

# stats <jq-select> <jq-number-field>: "count p50 p90" (nearest rank), or "0 - -".
stats() {
    jq -s -r --arg field "$2" "
        [ .[] | select($1) | .[\$field] | select(type == \"number\") ] | sort as \$v
        | (\$v | length) as \$n
        | if \$n == 0 then \"0 - -\" else
            \"\\(\$n) \\(\$v[((\$n * 0.5) | ceil) - 1]) \\(\$v[((\$n * 0.9) | ceil) - 1])\"
          end" "$records"
}

total="$(jq -s 'length' "$records")"
if ((total == 0)); then
    echo "no latency records${file:+ in $file}$( ((since)) && echo " since $since")" >&2
    exit 2
fi

failed=0
check() { # check <label> <p50> <limit> <count>
    local label="$1" p50="$2" limit="$3" count="$4"
    if ((count == 0)); then
        echo "  $label: n/a (no samples)"
        ((strict)) && failed=1
    elif ((p50 < limit)); then
        echo "  $label: PASS p50 ${p50} ms < ${limit} ms"
    else
        echo "  $label: FAIL p50 ${p50} ms >= ${limit} ms"
        failed=1
    fi
}

tap='.side == "app" and .event == "play" and .trigger == "tap"'
printf 'tap -> audible (play_ms), %s plays\n' "$(jq -s "[.[] | select($tap)] | length" "$records")"
printf '  %-11s %6s %9s %9s\n' source n p50_ms p90_ms
declare -A n50 nn
for src in local prefetched innertube ytdlp; do
    read -r n p50 p90 <<<"$(stats "$tap and .source == \"$src\"" play_ms)"
    printf '  %-11s %6s %9s %9s\n' "$src" "$n" "$p50" "$p90"
    nn[$src]="$n"
    n50[$src]="$p50"
done
read -r n p50 p90 <<<"$(stats "$tap and (.source == \"innertube\" or .source == \"ytdlp\")" play_ms)"
printf '  %-11s %6s %9s %9s\n' "cold" "$n" "$p50" "$p90"
cold_n="$n"
cold_p50="$p50"
failures="$(jq -s "[.[] | select(.side == \"app\" and .event == \"play_failed\")] | length" "$records")"
echo "  failed plays: $failures; non-tap plays (auto/retry): $(
    jq -s '[.[] | select(.side == "app" and .event == "play" and .trigger != "tap")] | length' "$records"
)"

echo "core extraction (ms by path)"
printf '  %-11s %6s %9s %9s %7s\n' path n p50_ms p90_ms errors
for path in innertube ytdlp; do
    read -r n p50 p90 <<<"$(stats ".side == \"core\" and .event == \"extract\" and .path == \"$path\"" ms)"
    errs="$(jq -s "[.[] | select(.side == \"core\" and .event == \"extract\" and .path == \"$path\" and has(\"error\"))] | length" "$records")"
    printf '  %-11s %6s %9s %9s %7s\n' "$path" "$n" "$p50" "$p90" "$errs"
done

echo "criteria"
check "cold (< ${COLD_MS} ms)" "${cold_p50//-/0}" "$COLD_MS" "$cold_n"
check "prefetched (< ${PREFETCHED_MS} ms)" "${n50[prefetched]//-/0}" "$PREFETCHED_MS" "${nn[prefetched]}"
check "local (< ${LOCAL_MS} ms)" "${n50[local]//-/0}" "$LOCAL_MS" "${nn[local]}"
if ((cold_n + nn[prefetched] + nn[local] == 0)); then
    echo "  no tap plays yet" >&2
    exit 2
fi
exit "$failed"

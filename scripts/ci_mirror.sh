#!/bin/bash

# ============================================================================
# CI mirror: reproduce what CI runs, locally, before push.
#
# `flutter clean` first, for the same reason the Python repos build a throwaway
# venv: a stale incremental build can hide a real failure, and a pre-push gate
# that only passes on an already-warm tree is not a gate.
#
# Three checks here have no equivalent in the sibling Flutter repos:
#   * the 100% line-coverage gate, which is this repo's hard bar;
#   * the completeness gate that keeps it honest, since a lib/ file no test
#     imports is missing from lcov.info entirely rather than reported at 0%;
#   * the release APK build (staged, warm gradle daemon), the shipping artefact. No product
#     flavors, so the artefact is app-release.apk. The web build is not built
#     here yet: desktop (web in a Chrome --app window) is a later phase.
# ============================================================================

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly REPO_DIR

# Run the SDK pinned in .fvmrc, not whatever `flutter` is on PATH: the system
# one lags the pin (a 3.47 pub get rewrites pubspec.lock and dirties the tree,
# which voids the stage ledger and the gate stamp).
pinned_sdk() {
    local version sdk
    version="$(jq -r '.flutter // empty' "$REPO_DIR/.fvmrc" 2>/dev/null || true)"
    sdk="${FVM_VERSIONS:-$HOME/sdk/fvm/versions}/$version/bin"
    [[ -n $version && -x $sdk/flutter ]] && echo "$sdk"
    return 0
}
PINNED_BIN="$(pinned_sdk)"
[[ -n $PINNED_BIN ]] && export PATH="$PINNED_BIN:$PATH"

log() { printf '==> %s\n' "$1"; }

# Echoes the path of the lcov report, or exits when the test run never made it.
coverage_report() {
    local file="$REPO_DIR/coverage/lcov.info"
    if [[ ! -f "$file" ]]; then
        echo "error: $file is missing; did the test run fail?" >&2
        exit 1
    fi
    echo "$file"
}

# Files under lib/ that legitimately never appear in lcov.info, each with the
# reason. A file no test imports is simply absent from the report, so the
# percentage gate below cannot see it — "100%" of a denominator that quietly
# excludes half the platform layer is a gate that fails open. Every absence has
# to be listed here, on purpose, or the build stops.
declare -rA COVERAGE_EXEMPT=(
    # An exemption is a suppression; adding an entry needs asking first.
    # host_web.dart imports package:web (dart:js_interop), which the VM test
    # runner cannot load. Its logic lives in web_token.dart / http_transport
    # .dart (100% covered); what is left is ~15 lines of browser glue,
    # verified by the headless web build check instead.
    [lib/host/host_web.dart]="browser-only glue (package:web); logic tested in web_token/http_transport"
)

# `flutter test --coverage` instruments lib/ only, which is why this walks lib/.
#
# Fails when a lib/ file is missing from the report without being exempt, and
# when an exemption has gone stale — an entry that is now covered, or names a
# file that no longer exists, is a lie the next reader would trust.
enforce_coverage_completeness() {
    local file
    file="$(coverage_report)"
    local status=0 path

    while IFS= read -r path; do
        if grep -qxF "SF:$path" "$file"; then
            continue
        fi
        if [[ -v "COVERAGE_EXEMPT[$path]" ]]; then
            echo "  exempt: $path — ${COVERAGE_EXEMPT[$path]}"
            continue
        fi
        echo "error: $path is in lib/ but absent from lcov.info: no test" \
            "imports it, so the coverage gate never sees it. Add a test, or" \
            "add it to COVERAGE_EXEMPT with the reason." >&2
        status=1
    done < <(find lib -name '*.dart' | sort)

    for path in "${!COVERAGE_EXEMPT[@]}"; do
        if [[ ! -f "$path" ]]; then
            echo "error: COVERAGE_EXEMPT lists $path, which does not exist" >&2
            status=1
        elif grep -qxF "SF:$path" "$file"; then
            echo "error: $path is covered now; drop its COVERAGE_EXEMPT entry" >&2
            status=1
        fi
    done

    return "$status"
}

# Lists "<file>:<line>" for every uncovered line, minus those the source marks
# with `// coverage:ignore-line`.
#
# lcov itself does not honour that marker -- it is a convention this gate
# implements, so an unreachable line is opted out *at the line*, in the source,
# next to its reason. That is far narrower than exempting a whole file, which
# is what would otherwise drop its covered lines out of the denominator too.
uncovered_lines() {
    local file
    file="$(coverage_report)"
    local source line
    while IFS= read -r entry; do
        source="${entry%%:*}"
        line="${entry##*:}"
        # The marker sits on the line itself or on any line directly above it,
        # so a multi-line justification comment still applies.
        local probe=$((line - 1)) marked=0
        if sed -n "${line}p" "$source" | grep -q 'coverage:ignore-line'; then
            marked=1
        fi
        while [[ $marked -eq 0 && $probe -gt 0 ]]; do
            local text
            text="$(sed -n "${probe}p" "$source")"
            if [[ "$text" =~ coverage:ignore-line ]]; then
                marked=1
                break
            fi
            # Keep walking only while we are still inside a comment block.
            [[ "$text" =~ ^[[:space:]]*// ]] || break
            probe=$((probe - 1))
        done
        [[ $marked -eq 1 ]] || echo "$entry"
    done < <(awk -F: '
        /^SF:/ { source = $2 }
        /^DA:/ { split($2, a, ","); if (a[2] == 0) print source ":" a[1] }
    ' "$file")
}

# Fails unless every line in the lcov report was hit, ignoring lines the source
# explicitly marks unreachable. Parsed from the DA records rather than
# lcov --summary so the check needs no extra tool on a CI runner.
enforce_full_coverage() {
    local file
    file="$(coverage_report)"
    local found hit missed
    found="$(awk -F: '/^LF:/{s+=$2} END{print s+0}' "$file")"
    hit="$(awk -F: '/^LH:/{s+=$2} END{print s+0}' "$file")"
    mapfile -t missed < <(uncovered_lines)
    echo "Lines covered: $hit / $found (${#missed[@]} unexplained)"
    if [[ ${#missed[@]} -gt 0 ]]; then
        printf 'error: uncovered line: %s\n' "${missed[@]}" >&2
        echo "Add a test, or mark it // coverage:ignore-line with a reason." >&2
        exit 1
    fi
}

# Stage ledger: "<HEAD tree> <stage>" lines in $GIT_DIR/ci-mirror-stages.
#
# The whole mirror is minutes long and a Claude Code action may not exceed 60 s,
# so each stage can run alone (`ci_mirror.sh --stage <name>`) and a full run
# skips stages that already passed, in order, on the SAME committed tree. The
# ledger is only trusted while tracked files match HEAD; a dirty tree neither
# records nor skips. `--fresh` forgets the ledger, so the next full run starts
# from `flutter clean` again.
readonly APK_STAGE_HELPER="${CI_APK_STAGE:-$HOME/.claude/scripts/ci_apk_stage.sh}"
readonly STAGES=(clean pub-get analyze format test coverage apk-prep apk-dart apk-kotlin apk-assemble)

ledger_path() { echo "$(git rev-parse --git-dir)/ci-mirror-stages"; }

tree_is_clean() { [[ -z "$(git status --porcelain --untracked-files=no)" ]]; }

stage_done() {
    tree_is_clean || return 1
    local path
    path="$(ledger_path)"
    [[ -f "$path" ]] && grep -qxF "$(git rev-parse 'HEAD^{tree}') $1" "$path"
}

record_stage() {
    tree_is_clean || return 0
    echo "$(git rev-parse 'HEAD^{tree}') $1" >>"$(ledger_path)"
}

run_stage() {
    case "$1" in
        clean) flutter clean ;;
        pub-get) flutter pub get ;;
        analyze) flutter analyze --fatal-infos --fatal-warnings ;;
        format) dart format --set-exit-if-changed lib/ test/ ;;
        # One test process at a time: parallel loaders race for the Dart
        # Development Service under load and abort the coverage collection.
        test) flutter test --coverage --concurrency=1 ;;
        coverage)
            enforce_coverage_completeness
            enforce_full_coverage
            ;;
        # The release APK, split so each stage fits the 60 s action cap and
        # reuses the warm gradle daemon (ci_apk_stage.sh). No `--flavor`: this
        # repo declares no product flavors. One ABI (arm64) locally; CI builds
        # the fat `flutter build apk --release` itself.
        apk-prep | apk-dart | apk-kotlin | apk-assemble) "$APK_STAGE_HELPER" "$REPO_DIR" "${1#apk-}" ;;
        *)
            echo "error: unknown stage '$1' (stages: ${STAGES[*]})" >&2
            exit 2
            ;;
    esac
}

# Runs one stage, then records it. Skips it when the ledger already has it.
do_stage() {
    local name="$1"
    if stage_done "$name"; then
        log "$name (already passed on this tree; skipped)"
        return
    fi
    log "$name"
    run_stage "$name"
    record_stage "$name"
}

main() {
    cd "$REPO_DIR"

    # CI has already run the individual steps by this point and only needs the
    # completeness check, whose exemption list lives here so that the local
    # gate and the remote one cannot disagree.
    if [[ "${1:-}" == "--coverage-completeness-only" ]]; then
        enforce_coverage_completeness
        return
    fi

    # Both coverage gates, for a CI job that has already run the test step.
    # CI calls this rather than reimplementing the check, so the definition of
    # "100%" -- including which lines are explicitly unreachable -- lives in
    # exactly one place.
    if [[ "${1:-}" == "--coverage-only" ]]; then
        enforce_coverage_completeness
        enforce_full_coverage
        return
    fi

    if [[ "${1:-}" == "--fresh" ]]; then
        rm -f "$(ledger_path)"
        shift
    fi

    if [[ "${1:-}" == "--stage" ]]; then
        [[ -n "${2:-}" ]] || {
            echo "usage: ci_mirror.sh --stage <${STAGES[*]}>" >&2
            exit 2
        }
        do_stage "$2"
        return
    fi

    local name
    for name in "${STAGES[@]}"; do
        do_stage "$name"
    done

    echo "CI mirror passed."
}

main "$@"

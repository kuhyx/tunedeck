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

# shellcheck source=scripts/lib_coverage.sh
source "$REPO_DIR/scripts/lib_coverage.sh"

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

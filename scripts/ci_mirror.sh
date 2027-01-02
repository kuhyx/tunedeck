#!/bin/bash

# ============================================================================
# CI mirror (the name is historical): the full checks, locally, before push.
#
# `flutter clean` first, for the same reason the Python repos build a throwaway
# venv: a stale incremental build can hide a real failure, and a pre-push gate
# that only passes on an already-warm tree is not a gate.
#
# One check here has no equivalent in the sibling Flutter repos:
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

# Stage ledger: "<HEAD tree> <stage>" lines in $GIT_DIR/ci-mirror-stages.
#
# The whole mirror is minutes long and a Claude Code action may not exceed 60 s,
# so each stage can run alone (`ci_mirror.sh --stage <name>...`) and a full run
# skips stages that already passed, in order, on the SAME committed tree. The
# ledger is only trusted while tracked files match HEAD; a dirty tree neither
# records nor skips. `--fresh` forgets the ledger, so the next full run starts
# from `flutter clean` again.
readonly APK_STAGE_HELPER="${CI_APK_STAGE:-$HOME/.claude/scripts/ci_apk_stage.sh}"
readonly STAGES=(clean pub-get format test-app test-wcag test-rest apk-prep apk-dart apk-kotlin apk-r8 apk-native apk-assets apk-assemble)

# Paths no stage reads (extended regex): Markdown, the GitHub workflows, and the
# PC-side log inbox, which has its own pytest suite. ci.yml skips the same set,
# but for the workflows: a changed workflow must run.
readonly NOT_APP_INPUT='\.md$|^\.github/|^tools/log_inbox/'

ledger_path() { echo "$(git rev-parse --git-dir)/ci-mirror-stages"; }

tree_is_clean() { [[ -z "$(git status --porcelain --untracked-files=no)" ]]; }

stage_done() {
    tree_is_clean || return 1
    local path
    path="$(ledger_path)"
    [[ -f "$path" ]] || return 1
    grep -qxF "$(git rev-parse 'HEAD^{tree}') $1" "$path" && return 0
    untouched_app_carry "$1" "$path"
}

# A stage that passed on a recent ancestor still holds when everything since
# then is outside the app (NOT_APP_INPUT: no asset, test or build input), so a
# one-line spec edit no longer reruns the minutes-long mirror. Any other path
# in the diff, or no ancestor in the last 50, means rerun.
untouched_app_carry() {
    local stage="$1" path="$2" commit changed
    for commit in $(git rev-list --max-count=50 HEAD); do
        grep -qxF "$(git rev-parse "$commit^{tree}") $stage" "$path" || continue
        changed="$(git diff --name-only "$commit" HEAD)"
        [[ -n $changed ]] && ! grep -qvE "$NOT_APP_INPUT" <<<"$changed" && return 0
        return 1
    done
    return 1
}

record_stage() {
    tree_is_clean || return 0
    echo "$(git rev-parse 'HEAD^{tree}') $1" >>"$(ledger_path)"
}

run_stage() {
    case "$1" in
        clean) flutter clean ;;
        pub-get) flutter pub get ;;
        format) dart format --set-exit-if-changed lib/ test/ ;;
        # One test process at a time: parallel loaders race for the Dart
        # Development Service under load and abort the run. Three stages, since
        # the whole suite takes more than 60 s; test-rest is every test file
        # that the other two do not name, so a new one is never left out.
        test-app) flutter test --concurrency=1 test/app ;;
        test-wcag) flutter test --concurrency=1 test/wcag_test.dart ;;
        test-rest)
            find test -name '*_test.dart' -not -path 'test/app/*' \
                -not -path test/wcag_test.dart -print0 |
                sort -z | xargs -0 flutter test --concurrency=1
            ;;
        # The release APK, split so each stage fits the 60 s action cap and
        # reuses the warm gradle daemon (ci_apk_stage.sh). No `--flavor`: this
        # repo declares no product flavors. One ABI (arm64) locally; CI builds
        # the fat `flutter build apk --release` itself. r8, native and assets
        # pre-build parts of assemble: alone it ran 64 s under load (Chaquopy,
        # CMake, R8 and packaging in one gradle call).
        apk-prep | apk-dart | apk-kotlin | apk-r8 | apk-native | apk-assets | apk-assemble) "$APK_STAGE_HELPER" "$REPO_DIR" "${1#apk-}" ;;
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
    local name
    cd "$REPO_DIR"

    if [[ "${1:-}" == "--fresh" ]]; then
        rm -f "$(ledger_path)"
        shift
    fi

    if [[ "${1:-}" == "--stage" ]]; then
        [[ -n "${2:-}" ]] || {
            echo "usage: ci_mirror.sh --stage <${STAGES[*]}>..." >&2
            exit 2
        }
        shift
        # Several names run in the order given, so the manual-stage hooks in
        # .pre-commit-config.yaml can each take a slice of the mirror.
        for name in "$@"; do
            do_stage "$name"
        done
        return
    fi

    for name in "${STAGES[@]}"; do
        do_stage "$name"
    done

    echo "CI mirror passed."
}

main "$@"

#!/bin/bash
# Coverage gates for ci_mirror.sh: the report must exist, every lib/ file
# must appear in it (or be exempt with a reason), and every line must be hit
# (or carry `// coverage:ignore-line`). Sourced; needs REPO_DIR set.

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

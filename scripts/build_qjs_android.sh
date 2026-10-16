#!/bin/bash

# ============================================================================
# build_qjs_android.sh — build the QuickJS-NG CLI the Android host runs as
# yt-dlp's JS runtime (EJS challenge solving), statically linked against
# Bionic with the NDK, into android/app/src/main/jniLibs/<abi>/libqjs.so.
#
# Why not the upstream qjs-linux-* release binaries: they are static musl
# builds, and on x86_64 musl (and their mimalloc) make the legacy open /
# access / readlink syscalls. Android's app seccomp filter only admits the
# syscalls Bionic uses, so the process dies with SIGSYS (exit -31) before
# printing a byte. A Bionic static build only issues allowed syscalls.
#
# Android only lets an app exec files from nativeLibraryDir, hence the
# lib*.so name and useLegacyPackaging in android/app/build.gradle.kts.
#
# Usage: scripts/build_qjs_android.sh <x86_64|arm64-v8a> [version]
#   One ABI per call so each fits the 60 s action cap. Version defaults to
#   the latest quickjs-ng release. Wrap in ~/.claude/scripts/capped.sh.
# Needs: gh, cmake, ninja, readelf, file, the NDK Flutter pins (FlutterExtension.kt).
# ============================================================================

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly REPO_DIR
readonly JNI_DIR="$REPO_DIR/android/app/src/main/jniLibs"
readonly WORK_ROOT="$REPO_DIR/build/qjs"
readonly NDK_VERSION="28.2.13676358"
readonly NDK="${ANDROID_NDK_HOME:-$HOME/sdk/Android/Sdk/ndk/$NDK_VERSION}"
readonly API_LEVEL=24

usage() {
    echo "Usage: $(basename "$0") <x86_64|arm64-v8a> [version]" >&2
    exit 2
}

# Download and unpack the tagged source once per version.
fetch_source() {
    local version="$1" src="$WORK_ROOT/src-$1"
    if [[ ! -f "$src/qjs.c" ]]; then
        mkdir -p "$src"
        gh api "repos/quickjs-ng/quickjs/tarball/$version" \
            | tar -xz -C "$src" --strip-components=1
    fi
    echo "$src"
}

main() {
    [[ $# -ge 1 ]] || usage
    local abi="$1" version="${2:-}"
    [[ "$abi" == x86_64 || "$abi" == arm64-v8a ]] || usage
    [[ -d "$NDK" ]] || {
        echo "error: NDK $NDK_VERSION not found at $NDK" >&2
        exit 2
    }
    if [[ -z "$version" ]]; then
        version="$(gh api repos/quickjs-ng/quickjs/releases/latest --jq .tag_name)"
    fi
    local src build="$WORK_ROOT/build-$version-$abi"
    src="$(fetch_source "$version")"
    cmake -S "$src" -B "$build" -G Ninja \
        -DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" \
        -DANDROID_ABI="$abi" -DANDROID_PLATFORM="$API_LEVEL" \
        -DCMAKE_BUILD_TYPE=Release -DQJS_BUILD_CLI_STATIC=ON >/dev/null
    cmake --build "$build" --target qjs_exe -j "$(nproc)" >/dev/null
    local exe="$build/qjs"
    # `file` reports "dynamically linked" for this binary only because
    # upstream links qjs with --export-dynamic (a .dynamic section for native
    # modules). Static means no program interpreter and no DT_NEEDED.
    if readelf -l "$exe" | grep -q INTERP || readelf -d "$exe" | grep -q NEEDED; then
        echo "error: $exe is not statically linked: $(file -b "$exe")" >&2
        exit 1
    fi
    mkdir -p "$JNI_DIR/$abi"
    install -m 755 "$exe" "$JNI_DIR/$abi/libqjs.so"
    # Debug info is ~75% of the file and nothing on a phone reads it.
    "$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-strip" "$JNI_DIR/$abi/libqjs.so"
    echo "$abi: quickjs-ng $version -> jniLibs/$abi/libqjs.so (no INTERP, no NEEDED)"
}

main "$@"

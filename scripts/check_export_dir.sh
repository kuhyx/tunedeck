#!/bin/bash

# ============================================================================
# JVM unit test for the Android export-dir seam (ExportDir.kt): a phone-slot
# build must never share prod's Music/tunedeck/. Compiles the pure Kotlin file
# and its JUnit test with Gradle's bundled Kotlin compiler (Gradle's own
# testDebugUnitTest needs a mockable android.jar that the FOSS SDK cannot
# build, and would also run Chaquopy), then runs JUnit. Needs JAVA_HOME or
# `java` on PATH; JUnit comes from the Gradle cache (pulled by any build).
# ============================================================================

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
readonly ROOT
readonly KT="$ROOT/android/app/src"
GRADLE_LIB="${GRADLE_LIB:-}"
if [[ -z $GRADLE_LIB ]]; then
    GRADLE_LIB="$(find "$HOME/.gradle/wrapper/dists" -maxdepth 5 -type d -path '*/lib' | sort -V | tail -n 1)"
fi
[[ -n $GRADLE_LIB && -d $GRADLE_LIB ]] || { echo "no Gradle dist lib dir (set GRADLE_LIB)" >&2; exit 2; }

jar() { find "$1" -maxdepth 1 -name "$2" | sort -V | tail -n 1; }
JUNIT="$(find "$HOME/.gradle/caches/modules-2/files-2.1/junit/junit" -name 'junit-4*.jar' ! -name '*sources*' | sort -V | tail -n 1)"
HAMCREST="$(find "$HOME/.gradle/caches/modules-2/files-2.1/org.hamcrest/hamcrest-core" -name 'hamcrest-core-*.jar' ! -name '*sources*' | sort -V | tail -n 1)"
[[ -n $JUNIT && -n $HAMCREST ]] || { echo "junit/hamcrest not in the Gradle cache" >&2; exit 2; }

COMPILER_CP="$(jar "$GRADLE_LIB" 'kotlin-compiler-embeddable-*.jar'):$(jar "$GRADLE_LIB" 'kotlin-stdlib-*.jar'):$(jar "$GRADLE_LIB" 'kotlin-script-runtime-*.jar'):$(jar "$GRADLE_LIB" 'kotlin-reflect-*.jar'):$(jar "$GRADLE_LIB" 'kotlin-daemon-embeddable-*.jar'):$(jar "$GRADLE_LIB" 'kotlinx-coroutines-core-jvm-*.jar'):$(jar "$GRADLE_LIB" 'annotations-*.jar')"

OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT

java -cp "$COMPILER_CP" org.jetbrains.kotlin.cli.jvm.K2JVMCompiler -no-stdlib -no-reflect \
    -cp "$JUNIT:$(jar "$GRADLE_LIB" 'kotlin-stdlib-*.jar')" -d "$OUT" \
    "$KT/main/kotlin/com/kuhy/tunedeck/ExportDir.kt" \
    "$KT/test/kotlin/com/kuhy/tunedeck/ExportDirTest.kt"
java -cp "$OUT:$JUNIT:$HAMCREST:$(jar "$GRADLE_LIB" 'kotlin-stdlib-*.jar')" \
    org.junit.runner.JUnitCore com.kuhy.tunedeck.ExportDirTest

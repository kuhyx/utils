#!/bin/bash
# Kotlin unit tests of the plugin, on the JVM with Robolectric. The build in
# scripts/android_tests runs in a throwaway folder, with the Gradle wrapper of a
# throwaway app. Usage: scripts/test_android.sh

set -euo pipefail

PACKAGE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly PACKAGE_DIR
readonly COMPILE_SDK=36
WORK="$(mktemp -d)"
readonly WORK
trap 'rm -rf "$WORK"' EXIT

flutter create --template=app --platforms=android --project-name=probe \
    "$WORK/probe" >/dev/null
SDK="${ANDROID_HOME:-$(flutter config --machine | jq -r '."android-sdk"')}"
FLUTTER="$(sed -n 's/^flutter\.sdk=//p' "$WORK/probe/android/local.properties")"

cp -r "$PACKAGE_DIR/scripts/android_tests" "$WORK/tests"
"$WORK/probe/android/gradlew" --quiet --console=plain -p "$WORK/tests" \
    -PpackageDir="$PACKAGE_DIR" \
    -PandroidJar="$SDK/platforms/android-$COMPILE_SDK/android.jar" \
    -Pengine="$(<"$FLUTTER/bin/cache/engine.stamp")" \
    test

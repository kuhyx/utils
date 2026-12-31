#!/bin/bash

# ============================================================================
# Run a gate of this repo that is written in Dart, compiled.
#
# A hook runs on every commit, so it never goes through `dart run`. The program
# is compiled once per state of its source into ~/.cache/kuhy-utils/gates and
# shared by every checkout with that source.
#
# Exit 125 means "no compiled gate here": no dart on this machine, a compile
# that failed, or UTILS_GATE=python. The caller then runs the Python check.
# That is the way back: `UTILS_GATE=python git commit`.
#
# Usage: scripts/dart_gate.sh <package dir> <program in its bin/> [args...]
# ============================================================================

set -euo pipefail

UTILS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly UTILS_ROOT
readonly CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/kuhy-utils/gates"
readonly NO_GATE=125
readonly OLD_DAYS=30

# One hash over the source of the package and of what the gates share.
source_hash() {
    local package="$1"
    (
        cd "$UTILS_ROOT"
        find "$package/bin" "$package/lib" python_compat_dart/lib \
            "$package/pubspec.yaml" python_compat_dart/pubspec.yaml \
            -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum
    ) | sha256sum | cut -c1-16
}

compile() {
    local package="$1" program="$2" exe="$3" build log
    mkdir -p "$CACHE"
    build="$(mktemp -d "$CACHE/.build.XXXXXX")"
    log="$build/log"
    # The source is copied: a hook must leave nothing behind in the checkout.
    if (
        cd "$UTILS_ROOT"
        mkdir -p "$build/python_compat_dart" "$build/$package"
        cp -R python_compat_dart/{lib,pubspec.yaml} "$build/python_compat_dart/"
        cp -R "$package"/{bin,lib,pubspec.yaml} "$build/$package/"
        cd "$build/$package"
        dart pub get && dart compile exe "bin/$program.dart" -o "$build/exe"
    ) >"$log" 2>&1; then
        mv "$build/exe" "$exe"
        rm -rf "$build"
        find "$CACHE" -maxdepth 1 -type f -atime "+$OLD_DAYS" -delete
        return 0
    fi
    echo "dart_gate: $package did not compile, the Python check runs:" >&2
    tail -n 5 "$log" >&2
    rm -rf "$build"
    return 1
}

main() {
    local package="$1" program="$2" exe
    shift 2
    [[ "${UTILS_GATE:-dart}" != python ]] || exit "$NO_GATE"
    exe="$CACHE/$program-$(source_hash "$package")"
    if [[ ! -x "$exe" ]]; then
        command -v dart >/dev/null || exit "$NO_GATE"
        compile "$package" "$program" "$exe" || exit "$NO_GATE"
    fi
    exec "$exe" "$@"
}

main "$@"

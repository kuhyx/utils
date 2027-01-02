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
#        scripts/dart_gate.sh --path <package dir> <program in its bin/>
#        scripts/dart_gate.sh --warm
# --path runs nothing and says where the compiled program is. For a program
# whose own exit code may be 125.
# --warm compiles every program that a launcher of this repo names and runs
# none. The gate-cap timer does that each hour: a commit has 10 s, and the
# compile of a new source would take most of them.
# ============================================================================

set -euo pipefail

UTILS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly UTILS_ROOT
# Without HOME, `~` is the home that the system knows for this user.
if [[ -z "${HOME:-}" ]]; then
    unset HOME
    HOME=~
    export HOME
fi
# A launcher that is called with another HOME sets UTILS_GATE_CACHE.
readonly CACHE="${UTILS_GATE_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/kuhy-utils/gates}"
readonly NO_GATE=125
readonly OLD_DAYS=30

# The package and, one per line, every package of this repo it reaches: by
# `path: ../x`, or by the `path: x` of a git pin.
with_shared() {
    local -a queue=("$1")
    local seen=" $1 " package shared
    while ((${#queue[@]})); do
        package="${queue[0]}"
        queue=("${queue[@]:1}")
        echo "$package"
        while read -r shared; do
            [[ "$seen" != *" $shared "* && -f "$UTILS_ROOT/$shared/pubspec.yaml" ]] || continue
            seen+="$shared "
            queue+=("$shared")
        done < <(sed -En 's|^ *path: (\.\./)?([^/ ]+) *$|\2|p' \
            "$UTILS_ROOT/$package/pubspec.yaml")
    done
}

# One hash over the source of the packages.
source_hash() {
    local -a packages
    mapfile -t packages < <(with_shared "$1")
    (
        cd "$UTILS_ROOT"
        # `bin` holds the program; a shared package has none.
        find "$1/bin" "${packages[@]/%//lib}" "${packages[@]/%//pubspec.yaml}" \
            -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum
    ) | sha256sum | cut -c1-16
}

compile() {
    local package="$1" program="$2" exe="$3" build log shared
    mkdir -p "$CACHE"
    build="$(mktemp -d "$CACHE/.build.XXXXXX")"
    log="$build/log"
    # The source is copied: a hook must leave nothing behind in the checkout.
    if (
        cd "$UTILS_ROOT"
        while read -r shared; do
            mkdir "$build/$shared"
            cp -R "$shared"/{lib,pubspec.yaml} "$build/$shared/"
        done < <(with_shared "$package")
        cp -R "$package/bin" "$build/$package/"
        cd "$build/$package"
        # A git pin gives way to the source of this checkout, which is what
        # the hash is about.
        echo "dependency_overrides:" >pubspec_overrides.yaml
        while read -r shared; do
            [[ "$shared" != "$package" ]] || continue
            printf '  %s:\n    path: ../%s\n' \
                "$(sed -n 's/^name: *//p' "../$shared/pubspec.yaml")" "$shared"
        done < <(with_shared "$package") >>pubspec_overrides.yaml
        dart pub get && dart compile exe "bin/$program.dart" -o "$build/exe"
        # In a sandbox the dart of the flutter package cannot mount its SDK, and
        # it says 0 all the same.
    ) >"$log" 2>&1 && [[ -s "$build/exe" ]]; then
        # Hooks run side by side, and a running program reads its own file: one
        # that another run has put here already must not be replaced.
        ln "$build/exe" "$exe" 2>/dev/null || [[ -x "$exe" ]] || mv "$build/exe" "$exe"
        rm -rf "$build"
        find "$CACHE" -maxdepth 1 -type f -atime "+$OLD_DAYS" -delete
        return 0
    fi
    echo "dart_gate: $package did not compile, the Python check runs:" >&2
    tail -n 5 "$log" >&2
    rm -rf "$build"
    return 1
}

# Each launcher that git knows, as one line of plain words.
launcher_words() {
    git -C "$UTILS_ROOT" ls-files -z '*.sh' '*.py' vmbox/bin/vm \
        coverage_gaps/bin/coverage-gaps ':!*/tests/*' ':!*_dart/*' |
        (cd "$UTILS_ROOT" && xargs -0 cat) | tr -s '\\\n",() ' ' '
}

warm() {
    local words file package program exe bad=0
    [[ "${UTILS_GATE:-dart}" != python ]] && command -v dart >/dev/null || return 0
    words="$(launcher_words)"
    for file in "$UTILS_ROOT"/*_dart/bin/*.dart; do
        program="$(basename "$file" .dart)"
        package="$(basename "$(dirname "$(dirname "$file")")")"
        # A launcher with several names works its program out: `package ${...}`.
        [[ "$words" == *" $package $program "* || "$words" == *" $package \${"* ]] || continue
        exe="$CACHE/$program-$(source_hash "$package")"
        [[ ! -x "$exe" ]] || continue
        if compile "$package" "$program" "$exe"; then echo "compiled $package $program"; else bad=1; fi
    done
    return "$bad"
}

main() {
    if [[ "${1:-}" == --warm ]]; then
        warm
        return
    fi
    local is_path=0
    if [[ "${1:-}" == --path ]]; then
        is_path=1
        shift
    fi
    local package="$1" program="$2" exe
    shift 2
    [[ "${UTILS_GATE:-dart}" != python ]] || exit "$NO_GATE"
    exe="$CACHE/$program-$(source_hash "$package")"
    if [[ ! -x "$exe" ]]; then
        command -v dart >/dev/null || exit "$NO_GATE"
        compile "$package" "$program" "$exe" || exit "$NO_GATE"
    fi
    if ((is_path)); then
        echo "$exe"
        return
    fi
    exec "$exe" "$@"
}

main "$@"

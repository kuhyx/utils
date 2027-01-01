#!/bin/bash

# ============================================================================
# Run the tests of every package in this repo, one after the other.
#
# The nightly test run on kuhy's PC calls it (CLAUDE.md, `nightly:`); no GitHub
# workflow does this (repo_contract/no_actions.py). A package is a folder with a
# tracked pyproject.toml, pubspec.yaml, package.json or test.sh, or a top-level
# folder with a tests/ of its own.
# Every package runs, also after a red one; the red ones are named at the end.
#
# Usage: scripts/test_all.sh [--list] [package ...]
# ============================================================================

set -euo pipefail

# The Dart twin, scripts_dart, runs where it can. The code below is the way
# back: no dart, or UTILS_GATE=python.
UTILS_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export UTILS_HOME
rc=0
"$UTILS_HOME/scripts/dart_gate.sh" scripts_dart test_all "$@" || rc=$?
[[ $rc -eq 125 ]] || exit "$rc"

cd "$(dirname "${BASH_SOURCE[0]}")/.."

# Python tests that open a window get a screen of their own, never kuhy's.
SCREEN=(env)
if command -v xvfb-run >/dev/null; then
    SCREEN=(xvfb-run -a -s "-screen 0 1600x1200x24")
fi

test_package() {
    local dir="$1" rc=0
    if [[ -z "$dir" || ! -d "$dir" ]]; then
        echo "no package named '$dir'"
        return 1
    fi
    if [[ -f "$dir/pyproject.toml" ]]; then
        # kuhy_credit is a sibling package that some of the others import.
        PYTHONPATH="$PWD/kuhy_credit" "${SCREEN[@]}" \
            scripts/run_subproject_tests.sh "$dir" -q --tb=short || rc=1
    elif compgen -G "$dir/tests/test_*.py" >/dev/null; then
        PYTHONPATH=. python3 -m pytest -q --tb=short "$dir/tests" || rc=1
    fi
    if [[ -f "$dir/pubspec.yaml" ]]; then
        # A test of plain Dart may start the dart that runs it, and that of
        # `flutter test` is another program.
        local tool=dart
        if grep -q 'sdk: flutter' "$dir/pubspec.yaml"; then tool=flutter; fi
        (cd "$dir" && "$tool" pub get >/dev/null && "$tool" test --reporter=failures-only) || rc=1
        # Tests of what only a browser has. The wrapper in /usr/local/bin hides
        # the line that tells flutter that the browser is ready.
        local web=()
        mapfile -t web < <(cd "$dir" && grep -rlF "@TestOn('browser')" test 2>/dev/null)
        if ((${#web[@]})); then
            (cd "$dir" && CHROME_EXECUTABLE=/usr/bin/chromium \
                "$tool" test --platform chrome --reporter=failures-only "${web[@]}") || rc=1
        fi
    fi
    if [[ -f "$dir/package.json" ]]; then
        (cd "$dir" && pnpm install --frozen-lockfile --silent && pnpm test) || rc=1
    fi
    if [[ -f "$dir/test.sh" ]]; then
        "$dir/test.sh" || rc=1
    fi
    return "$rc"
}

# The credit bar's own pages, opened in a real browser without a window.
test_credit_pages() {
    local rc=0
    python3 kuhy_credit/e2e/web_e2e.py || rc=1
    (cd kuhy_credit/flutter/example && flutter pub get >/dev/null && flutter build web --release >/dev/null) &&
        python3 kuhy_credit/e2e/flutter_web_e2e.py || rc=1
    return "$rc"
}

# Files that are made from one source must still match it.
test_generated() {
    local rc=0 check
    (cd kuhy_credit && python3 -m generator.generate --check) || rc=1
    for check in palette_check ramp_check structural_check; do
        python3 "unified-design-system/scripts/$check.py" || rc=1
    done
    scripts/check_md_naming.sh --all || rc=1
    return "$rc"
}

run_one() {
    case "$1" in
        credit_pages | generated) "test_$1" ;;
        *) test_package "$1" ;;
    esac
}

mapfile -t packages < <(
    git ls-files | grep -v '/example/' |
        sed -nE -e 's#^(.+)/(pyproject\.toml|pubspec\.yaml|package\.json|test\.sh)$#\1#p' \
            -e 's#^([^/]+)/tests/test_[^/]+\.py$#\1#p' |
        LC_ALL=C sort -u
)
packages+=(credit_pages generated)

if [[ "${1:-}" == "--list" ]]; then
    printf '%s\n' "${packages[@]}"
    exit 0
fi
if [[ $# -gt 0 ]]; then packages=("$@"); fi

red=()
for package in "${packages[@]}"; do
    echo "== $package"
    run_one "$package" || red+=("$package")
done

if [[ ${#red[@]} -gt 0 ]]; then
    printf 'FAILED %s\n' "${red[@]}"
    exit 1
fi
echo "all ${#packages[@]} packages passed"

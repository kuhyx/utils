#!/bin/bash

# ============================================================================
# Run one subproject's test suite from that subproject's directory.
#
# Every subproject here keeps its own pyproject.toml, and its pytest config
# (testpaths, --cov=..., coverage source) is relative to that directory --
# but pre-commit always runs hooks from the monorepo's git root. This wrapper
# supplies the missing `cd`, and fails loudly if the subproject is gone,
# rather than silently testing nothing.
#
# The tests run in an environment uv makes from that pyproject.toml, never on
# the packages this PC happens to have: when pacman dropped python-coverage,
# 17 of these suites went red at once with nothing wrong in them (2026-12-24).
# Only the interpreter is the system one, as uv's own has no matching Tk.
#
# Usage: scripts/run_subproject_tests.sh <subproject> [pytest args...]
# ============================================================================

set -euo pipefail

# The Dart twin, scripts_dart, runs where it can. The code below is the way
# back: no dart, or UTILS_GATE=python.
UTILS_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export UTILS_HOME
rc=0
"$UTILS_HOME/scripts/dart_gate.sh" scripts_dart run_subproject_tests "$@" || rc=$?
[[ $rc -eq 125 ]] || exit "$rc"

readonly REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly SCRIPT_NAME="$(basename "$0")"
readonly PYTHON=/usr/bin/python3
# The same pins as the packages that name pytest themselves (app_errors, plain_docs).
readonly PYTEST=(--with pytest==9.2.0 --with pytest-cov==7.1.0)

usage() {
    echo "Usage: $SCRIPT_NAME <subproject> [pytest args...]"
    echo "  <subproject>  directory under $REPO_ROOT holding a pyproject.toml"
    exit 1
}

main() {
    if [[ $# -lt 1 ]]; then
        usage
    fi
    local subproject="$1"
    shift
    local project_dir="$REPO_ROOT/$subproject"

    if [[ ! -f "$project_dir/pyproject.toml" ]]; then
        echo "Error: no $subproject/pyproject.toml under $REPO_ROOT" >&2
        echo "       (was the subproject renamed or removed?)" >&2
        exit 1
    fi

    cd "$project_dir"
    local extras
    extras="$("$PYTHON" -c 'import tomllib
project = tomllib.load(open("pyproject.toml", "rb"))["project"]
print(",".join(project.get("optional-dependencies", {})))')"
    exec uv run --quiet --no-project --isolated --python "$PYTHON" \
        --with-editable ".${extras:+[$extras]}" "${PYTEST[@]}" \
        python -m pytest "$@"
}

main "$@"

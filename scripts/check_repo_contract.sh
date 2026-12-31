#!/bin/bash

# ============================================================================
# Fail if the current repo breaks the repo contract: CLAUDE.md `## Commands`
# with run / test / test-changed / lint / coverage / coverage-gaps entries and
# a quiet scripts/test_changed.sh. See repo_contract/README.md.
#
# This is the REAL gate. Per-repo scripts/check_repo_contract.sh files are thin
# shims that exec this one -- do not overwrite this file with a shim.
#
# The check is the Dart program repo_contract_dart. The Python one
# (repo_contract/check.py) runs where dart_gate.sh finds no compiled gate, or
# with UTILS_GATE=python.
#
# Usage: scripts/check_repo_contract.sh [--repo PATH]   # default: cwd
# Exit: 0 pass, 1 violations, 2 not a repo / unreadable.
# ============================================================================

set -euo pipefail

UTILS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly UTILS_ROOT

main() {
    local rc=0
    # The compiled program lives in ~/.cache, so it is told where utils is.
    REPO_CONTRACT_UTILS="$UTILS_ROOT" "$UTILS_ROOT/scripts/dart_gate.sh" \
        repo_contract_dart check_repo_contract "$@" || rc=$?
    [[ $rc -eq 125 ]] || exit "$rc"
    PYTHONPATH="$UTILS_ROOT${PYTHONPATH:+:$PYTHONPATH}" \
        python3 "$UTILS_ROOT/repo_contract/check.py" "$@"
}

main "$@"

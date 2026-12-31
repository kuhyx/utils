#!/bin/bash

# ============================================================================
# Install the repo-contract gate into a repo and bootstrap its CLAUDE.md
# `## Commands` section plus scripts/test_changed.sh.
#
# Run this on EVERY new repo, right after `git init`. Idempotent. Pieces:
# scripts/check_repo_contract.sh shim, pre-commit hook, Commands section.
# No GitHub workflow: kuhy's repos use no GitHub Actions. A website
# (Vite/Astro/index.html build, or [agent_ready] in repo-contract.toml) also
# gets the AgentReady gate: config table, shim, hook.
# A Flutter app with android/ also gets the no-GMS-sign-in gate (shim + hook).
#
# The work is done by the Dart program repo_contract_dart. The Python one
# (repo_contract/install.py) runs where dart_gate.sh finds no compiled
# program, or with UTILS_GATE=python.
#
# Usage: scripts/install_repo_contract_gate.sh <repo> [--check] [--no-bootstrap]
# Exit: 0 contract satisfied | 1 violations left (e.g. <FILL IN>) | 2 not a git repo
# ============================================================================

set -euo pipefail

UTILS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly UTILS_ROOT

main() {
    if [[ $# -lt 1 ]]; then
        echo "Usage: $(basename "$0") <repo> [--check] [--no-bootstrap]" >&2
        exit 1
    fi
    local rc=0
    # The compiled program lives in ~/.cache, so it is told where utils is.
    REPO_CONTRACT_UTILS="$UTILS_ROOT" "$UTILS_ROOT/scripts/dart_gate.sh" \
        repo_contract_dart install_repo_contract_gate "$@" || rc=$?
    [[ $rc -eq 125 ]] || exit "$rc"
    PYTHONPATH="$UTILS_ROOT${PYTHONPATH:+:$PYTHONPATH}" \
        python3 -m repo_contract.install "$@"
}

main "$@"

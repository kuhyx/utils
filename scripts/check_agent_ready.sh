#!/bin/bash

# ============================================================================
# Fail if the current repo's website fails the AgentReady checker.
#
# Reads [agent_ready] from repo-contract.toml (dist = build dir, url = live
# site, skip = not a website), runs the build, then agent_ready/check.sh.
# See repo_contract/web.py and agent_ready/README.md.
#
# The pages also have to hold WCAG 2.2 AAA: check_wcag.sh runs after it, so each
# site that is wired for the one is checked for the other (kuhy, 2027-01-01).
#
# This is the REAL gate. Per-repo scripts/check_agent_ready.sh files are thin
# shims that exec this one -- do not overwrite this file with a shim.
#
# The gate is the Dart program repo_contract_dart. The Python one
# (repo_contract/agent_ready_gate.py) runs where dart_gate.sh finds no compiled
# gate, or with UTILS_GATE=python.
#
# Usage: scripts/check_agent_ready.sh [--repo PATH] [--strict] [--install]
# In a commit or push (gate_cap.sh sets GATE_CAP_END) it gets the few seconds
# of gate_cap/fit.sh: a slow laptop leaves the rest to the PC's night run.
# Exit: 0 pass | 1 FAIL | 2 bad config | 3 undeterminable (--strict only)
# ============================================================================

set -euo pipefail

UTILS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly UTILS_ROOT

agent_ready() {
    local box=()
    [[ -z "${GATE_CAP_END:-}" ]] || box=("$UTILS_ROOT/gate_cap/fit.sh" --)
    # The compiled program lives in ~/.cache, so it is told where utils is.
    export REPO_CONTRACT_UTILS="$UTILS_ROOT"
    local gate=("$UTILS_ROOT/scripts/dart_gate.sh" repo_contract_dart check_agent_ready)
    # Compiled before the box: a stopped compile would start anew every time.
    if "${gate[@]}" --help >/dev/null; then
        "${box[@]}" "${gate[@]}" "$@"
        return
    fi
    PYTHONPATH="$UTILS_ROOT${PYTHONPATH:+:$PYTHONPATH}" \
        "${box[@]}" python3 "$UTILS_ROOT/repo_contract/agent_ready_gate.py" "$@"
}

main() {
    local args=() status=0
    agent_ready "$@" || status=$?
    # Its own words (--strict, --install) mean nothing to the page check.
    while (($#)); do
        case "$1" in
            -h | --help) return "$status" ;;
            --repo) args=(--repo "${2:-.}"); shift ;;
            --repo=*) args=("$1") ;;
        esac
        shift
    done
    "$UTILS_ROOT/scripts/check_wcag.sh" "${args[@]}" || status=$?
    return "$status"
}

main "$@"

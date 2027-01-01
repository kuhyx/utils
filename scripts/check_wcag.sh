#!/bin/bash

# ============================================================================
# Fail if a page of the current repo is under WCAG 2.2 level AAA.
#
# Reads [wcag] from repo-contract.toml, else the dist and build of [agent_ready]
# or [site_app], builds in a copy and looks at every page in a real browser.
# See wcag_dart/CLAUDE.md. There is no Python twin: no dart, no check here.
#
# This is the REAL gate. Per-repo scripts/check_wcag.sh files are thin shims
# that exec this one: do not overwrite this file with a shim.
#
# Usage: scripts/check_wcag.sh [--repo PATH] [--dist DIR | --url URL] [--all]
# In a commit or push (gate_cap.sh sets GATE_CAP_END) it gets the few seconds
# of gate_cap/fit.sh: a slow laptop leaves the rest to the PC's night run.
# Exit: 0 pass or nothing to check | 1 FAIL or not compiled | 2 bad config
# ============================================================================

set -euo pipefail

UTILS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly UTILS_ROOT

main() {
    local box=()
    [[ -z "${GATE_CAP_END:-}" ]] || box=("$UTILS_ROOT/gate_cap/fit.sh" --)
    # The compiled program lives in ~/.cache, so it is told where utils is.
    export REPO_CONTRACT_UTILS="$UTILS_ROOT"
    local gate=("$UTILS_ROOT/scripts/dart_gate.sh" wcag_dart check_wcag)
    # Compiled before the box: a stopped compile would start anew every time.
    if "${gate[@]}" --help >/dev/null; then
        exec "${box[@]}" "${gate[@]}" "$@"
    fi
    echo "wcag: not checked; the PC's night run does it" >&2
    # By hand or on that night run, a check that did not run is no pass.
    [[ -n "${GATE_CAP_END:-}" ]] || ! command -v dart >/dev/null
}

main "$@"

#!/bin/bash
# Thin wrapper: run the AgentReady checker from any cwd.
#   check.sh dist <build-dir> [--act]
#   check.sh url <base-url> [--act]
# Exit codes: 0 all pass, 1 any FAIL, 2 usage error, 3 network undeterminable.
#
# The check is the Dart program agent_ready_dart. The Python one here runs where
# dart_gate.sh finds no compiled gate, or with UTILS_GATE=python.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly HERE
rc=0
"$HERE/../scripts/dart_gate.sh" agent_ready_dart check_agent_ready "$@" || rc=$?
[[ $rc -eq 125 ]] || exit "$rc"
PYTHONPATH="$(dirname "$HERE")${PYTHONPATH:+:$PYTHONPATH}" exec python3 -m agent_ready.check "$@"

#!/bin/bash

# ============================================================================
# Credit the focus minutes to the signed ledger, once. The harvest unit runs it.
#
# It is the Dart program of focus_project_dart. The Python one runs where
# dart_gate.sh finds no compiled program, or with UTILS_GATE=python.
# ============================================================================

set -euo pipefail

UTILS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly UTILS_ROOT

rc=0
"$UTILS_ROOT/scripts/dart_gate.sh" focus_project_dart harvest || rc=$?
[[ $rc -eq 125 ]] || exit "$rc"

cd /
exec /usr/bin/python3 -m focus_project.harvest

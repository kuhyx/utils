#!/bin/bash

# ============================================================================
# The app-errors command: take in the error reports, or mark one fixed.
#
# It is the Dart program of app_errors_dart. The Python one in the venv runs
# where dart_gate.sh finds no compiled program, or with UTILS_GATE=python.
# ============================================================================

set -euo pipefail

# ~/.local/bin/app-errors is a link to this file.
UTILS_ROOT="$(dirname "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")")"
readonly UTILS_ROOT

rc=0
"$UTILS_ROOT/scripts/dart_gate.sh" app_errors_dart app_errors "$@" || rc=$?
[[ $rc -eq 125 ]] || exit "$rc"

exec "$HOME/.local/share/app-errors/venv/bin/app-errors" "$@"

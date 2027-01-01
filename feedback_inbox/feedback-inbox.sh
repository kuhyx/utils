#!/bin/bash

# ============================================================================
# The feedback-inbox command: import the new bundles, or watch the new games.
#
# It is the Dart program of feedback_inbox_dart. The Python one in the venv
# runs where dart_gate.sh finds no compiled program, or with UTILS_GATE=python.
# ============================================================================

set -euo pipefail

# ~/.local/bin/feedback-inbox is a link to this file.
UTILS_ROOT="$(dirname "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")")"
readonly UTILS_ROOT

rc=0
"$UTILS_ROOT/scripts/dart_gate.sh" feedback_inbox_dart feedback_inbox "$@" || rc=$?
[[ $rc -eq 125 ]] || exit "$rc"

exec "$HOME/.local/share/feedback-inbox/venv/bin/feedback-inbox" "$@"

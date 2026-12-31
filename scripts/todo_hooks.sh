#!/bin/bash

# ============================================================================
# Run one todo_hooks subcommand (closer | sweep | trust | import-pr) from this
# utils checkout. This is the entry the .pre-commit-hooks.yaml hooks and the
# todo-drift systemd unit call, so a consuming repo needs no install step.
#
# It is the Dart program todo_hooks_dart. The Python one (todo_hooks/) runs where
# dart_gate.sh finds no compiled program, or with UTILS_GATE=python.
#
# Usage: scripts/todo_hooks.sh <subcommand> [args...]
# ============================================================================

set -euo pipefail

UTILS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly UTILS_ROOT

rc=0
"$UTILS_ROOT/scripts/dart_gate.sh" todo_hooks_dart todo_hooks "$@" || rc=$?
[[ $rc -eq 125 ]] || exit "$rc"

PYTHONPATH="$UTILS_ROOT${PYTHONPATH:+:$PYTHONPATH}" exec python3 -m todo_hooks "$@"

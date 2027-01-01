#!/bin/bash

# ============================================================================
# The full check of one edit by Claude Code. plain_docs/plain_docs/hook_gate.py
# starts it, for docs only; the JSON of the edit comes on stdin.
#
# It is the Dart program plain_docs_dart, or the Python hook where dart_gate.sh
# finds no compiled program, or with UTILS_GATE=python.
#
# Usage: scripts/plain_docs_hook.sh [--rewake] <event.json
# ============================================================================

set -euo pipefail

UTILS_ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)"
readonly UTILS_ROOT
export PLAIN_DOCS_HOME="$UTILS_ROOT/plain_docs"

# A compile must not eat the event, so both versions get their own copy.
event="$(cat)"
rc=0
"$UTILS_ROOT/scripts/dart_gate.sh" plain_docs_dart plain_docs_hook "$@" \
    <<<"$event" || rc=$?
[[ $rc -eq 125 ]] || exit "$rc"

exec "$PLAIN_DOCS_HOME/.venv/bin/python" -m plain_docs.hook "$@" <<<"$event"

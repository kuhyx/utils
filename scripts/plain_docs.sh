#!/bin/bash

# ============================================================================
# The command `plain-docs`: do the docs for humans use plain words?
#
# It is the Dart program plain_docs_dart; a Python worker in plain_docs/.venv
# parses the text. The Python checker runs where dart_gate.sh finds no compiled
# program, or with UTILS_GATE=python.
#
# plain_docs/install.sh links ~/.local/bin/plain-docs to this file.
#
# Usage: scripts/plain_docs.sh [--staged | --changed] [--show-pass] [PATH...]
# ============================================================================

set -euo pipefail

# Through the link in ~/.local/bin.
UTILS_ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)"
readonly UTILS_ROOT
export PLAIN_DOCS_HOME="$UTILS_ROOT/plain_docs"

rc=0
"$UTILS_ROOT/scripts/dart_gate.sh" plain_docs_dart plain_docs "$@" || rc=$?
[[ $rc -eq 125 ]] || exit "$rc"

exec "$PLAIN_DOCS_HOME/.venv/bin/plain-docs" "$@"

#!/bin/bash

# ============================================================================
# free-llm, free-llm-read-hook, free-llm-check-dir and omniroute-gateway: the
# link in ~/.local/bin that leads here says by its name which one to run.
#
# They are the Dart programs of omniroute_offload_dart. The Python ones in the
# venv run where dart_gate.sh finds no compiled program, or with
# UTILS_GATE=python.
# ============================================================================

set -euo pipefail

UTILS_ROOT="$(dirname "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")")"
NAME="$(basename "$0")"
readonly UTILS_ROOT NAME

# todoImplementer asks free-llm-check-dir with another HOME. The compiled
# programs and the venv are still in the real one.
home="$(getent passwd "$UID" | cut -d: -f6)"
if [[ -n "$home" && "$home" != "$HOME" ]]; then
    export UTILS_GATE_CACHE="$home/.cache/kuhy-utils/gates"
fi

rc=0
"$UTILS_ROOT/scripts/dart_gate.sh" omniroute_offload_dart "${NAME//-/_}" "$@" || rc=$?
[[ $rc -eq 125 ]] || exit "$rc"

exec "${home:-$HOME}/.local/share/omniroute-offload/venv/bin/$NAME" "$@"

#!/bin/bash
# ============================================================================
# gate_cap.sh LABEL -- COMMAND...: run one gate (a git hook stage, a check)
# under a hard ceiling of wall time, memory and CPU.
#
# The ceiling is set for the smallest PC in use, a 4-thread laptop with 8 GB:
#   time    10 s, then the whole process tree is stopped
#   memory  2 GiB, no swap (a quarter of 8 GB; swapping is what freezes a PC)
#   CPU     at most 3 threads' worth, and always one thread left free
# GATE_CAP_SEC / GATE_CAP_MEM_MB may only LOWER a limit. There is no switch
# that raises one: a gate that does not fit has to be made faster.
#
# A gate that hits a limit FAILS. It never passes unchecked.
#
# LABEL pre-commit and pre-push also run owasp/owasp.sh next to COMMAND, under
# the same ceiling. Every hook goes through here, so every repo has that gate.
# ============================================================================
set -euo pipefail

readonly MAX_SEC=10 MAX_MEM_MB=2048 MAX_THREADS=3

# lower VALUE MAX: VALUE when it is a whole number in 1..MAX, else MAX.
lower() {
    if [[ "$1" =~ ^[1-9][0-9]{0,5}$ ]] && (($1 < $2)); then echo "$1"; else echo "$2"; fi
}

main() {
    [[ $# -ge 3 && "$2" == "--" ]] || {
        echo "Usage: ${0##*/} LABEL -- COMMAND..." >&2
        exit 2
    }
    local label="$1" sec mem threads rc=0 start
    shift 2
    sec="$(lower "${GATE_CAP_SEC:-}" "$MAX_SEC")"
    mem="$(lower "${GATE_CAP_MEM_MB:-}" "$MAX_MEM_MB")"
    if [[ "$label" == pre-commit || "$label" == pre-push ]]; then
        set -- "$(dirname "${BASH_SOURCE[0]}")/../owasp/owasp.sh" hook "$label" -- "$@"
    fi
    threads=$(($(nproc --all) - 1))
    ((threads > MAX_THREADS)) && threads=$MAX_THREADS
    ((threads < 1)) && threads=1

    start="${EPOCHREALTIME/./}"
    # fit.sh reads this: the test hooks of one stage share the time that is left.
    export GATE_CAP_END=$((EPOCHSECONDS + sec))
    if systemctl --user show-environment >/dev/null 2>&1; then
        # gatecap.slice (systemd/) puts a hook ahead of heavy background work:
        # it is short and limited, and a slow PC must not make it miss its time.
        # A scope keeps this shell's stdin, env and cwd, which git hooks need.
        systemd-run --user --scope --quiet --collect --slice=gatecap.slice \
            --unit="gatecap-$$-$SRANDOM" \
            -p "RuntimeMaxSec=$sec" -p TimeoutStopSec=1 \
            -p "MemoryMax=${mem}M" -p MemorySwapMax=0 \
            -p "CPUQuota=$((threads * 100))%" \
            -- "$@" || rc=$?
    else
        echo "gate_cap: no user systemd here, so only the time limit holds" >&2
        timeout -k 1 "$sec" nice -n 10 "$@" || rc=$?
    fi

    local ms=$(((${EPOCHREALTIME/./} - start) / 1000))
    if ((rc != 0 && ms >= sec * 1000)); then
        echo "gate_cap: $label was stopped at its $sec s limit, so it did NOT pass." >&2
        echo "gate_cap: make the slow check faster (changed files only, cache, split)." >&2
        echo "gate_cap: if pre-commit was still installing its tools, run once: pre-commit install-hooks" >&2
        return 124
    elif ((rc == 137)); then
        echo "gate_cap: $label was killed, most likely at its $mem MB memory limit, so it did NOT pass." >&2
    fi
    return "$rc"
}

main "$@"

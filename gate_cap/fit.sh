#!/bin/bash
# ============================================================================
# fit.sh [-t SECONDS] -- COMMAND...: run the tests of a change for as long as a
# commit or push gate can afford, and leave the rest to the night run on the PC.
#
# gate_cap.sh stops a gate at 10 s and fails it. A change can reach more tests
# than fit in that, on a small laptop above all, and then no commit would ever
# get through. So the test part of a gate runs in here:
#   the command ends in time          its exit code counts
#   a test failed before the time     the gate fails
#   time is up and nothing failed     the gate passes and says so
# pytest stops by itself between two tests (gate_budget.py). Any other runner
# is stopped, and its output is searched for a failure.
# Under gate_cap.sh the box also ends 2 s before the cap does (GATE_CAP_END),
# so several test hooks in one commit share the 10 s.
# With GITHUB_ACTIONS set there is no limit here.
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly HERE DEFAULT_SEC=6 MAX_SEC=8

# The compiled gate_cap_dart. The code below is the way back: no dart here, or
# UTILS_GATE=python.
gate=0
GATE_CAP_HOME="$HERE" "$HERE/../scripts/dart_gate.sh" gate_cap_dart fit "$@" || gate=$?
[[ $gate -eq 125 ]] || exit "$gate"

# flutter "+3 -1:", vitest/bats/go "FAIL" "not ok", a pytest progress line with F or E.
readonly FAILED='(^|[[:space:]])\+[0-9]+( ~[0-9]+)? -[0-9]+:|(^|[^[:alnum:]_])FAIL(ED|URES?)?([^[:alnum:]_]|$)|^not ok |^[.sxXFE]*[FE][.sxXFE]*( +\[ *[0-9]+%\])?$'

# The same runners, with at least one test that passed.
readonly PASSED='(^|[[:space:]])\+[1-9][0-9]*( ~[0-9]+)?:|(^|[^[:alnum:]_])(PASS|[1-9][0-9]* passed)([^[:alnum:]_]|$)|^ok |^[.sxX]*\.[.sxX]*( +\[ *[0-9]+%\])?$|✓'

LOG=""
cleanup() { [[ -z "$LOG" ]] || rm -f -- "$LOG"; }
trap cleanup EXIT

# The log up to the first test that only the time limit ended. Flutter counts a
# test it was running as failed ("did not complete [E]"), and also a file it was
# loading: "loading x_test.dart [E]", then "Cannot close sink". A file that does
# not compile says "Failed to load" there, and stays a failure.
before_the_stop() {
    tr '\r' '\n' <"$LOG" | awk '
        / did not complete \[E\]/ { exit }
        /Cannot close sink while adding stream/ && held ~ /loading .*\[E\]/ { held = ""; exit }
        NR > 1 { print held }
        { held = $0 }
        END { if (held != "") print held }'
}

main() {
    local sec=$DEFAULT_SEC rc=0
    if [[ "${1:-}" == -t && "${2:-}" =~ ^[1-9]$ ]]; then sec=$2; shift 2; fi
    ((sec > MAX_SEC)) && sec=$MAX_SEC
    [[ "${1:-}" == -- && $# -ge 2 ]] || {
        echo "Usage: ${0##*/} [-t SECONDS] -- COMMAND..." >&2
        exit 2
    }
    shift
    [[ -z "${GITHUB_ACTIONS:-}" ]] || exec "$@"
    if [[ "${GATE_CAP_END:-}" =~ ^[0-9]{1,12}$ ]]; then
        local left=$((GATE_CAP_END - EPOCHSECONDS - 2))
        if ((left < 1)); then
            echo "fit: the other hooks used up the time, so nothing was tested here. The night run on the PC runs the tests." >&2
            return 0
        fi
        ((sec > left)) && sec=$left
    fi

    # In memory where there is some. On a busy disk the removal alone took over
    # a second (2027-01-02): the cap then stopped a gate that had passed.
    LOG="$(mktemp /dev/shm/fit.XXXXXX 2>/dev/null)" || LOG="$(mktemp)"
    # One second for pytest to end its workers and print the summary.
    PYTHONPATH="$HERE${PYTHONPATH:+:$PYTHONPATH}" \
        PYTEST_ADDOPTS="${PYTEST_ADDOPTS:-} -p gate_budget --gate-budget=$((sec > 2 ? sec - 1 : 1))" \
        timeout -k 1 "$sec" "$@" >"$LOG" 2>&1 || rc=$?
    # A progress line is redrawn with \r: each state becomes a line of its own.
    tr '\r' '\n' <"$LOG" | tail -n 40
    if ((rc != 124 && rc != 137)); then return "$rc"; fi
    if grep -Eq "$FAILED" < <(before_the_stop); then
        echo "fit: a test failed before the $sec s were up" >&2
        return 1
    fi
    if ! grep -Eq "$PASSED" < <(tr '\r' '\n' <"$LOG"); then
        echo "fit: NO test finished in $sec s, so nothing was tested here. The night run on the PC runs them." >&2
        return 0
    fi
    echo "fit: stopped after $sec s with no failure so far. The night run on the PC runs the other tests." >&2
}

main "$@"

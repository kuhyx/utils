#!/bin/bash
# Tests of fit.sh: what counts as a pass, a failure, and "the rest is for CI".
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
readonly FIT="$ROOT/gate_cap/fit.sh"
unset GITHUB_ACTIONS
fails=0

is() { # NAME WANT GOT
    if [[ "$2" == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: want '$2', got '$3'"; fails=1; fi
}
code() { local rc=0; "$FIT" -t 1 -- bash -c "$1" >/dev/null 2>&1 || rc=$?; echo "$rc"; }

is "a pass in time" 0 "$(code 'echo ok')"
is "a failure in time keeps its code" 3 "$(code 'exit 3')"
is "time up, nothing failed" 0 "$(code 'echo "00:01 +3: a"; sleep 9')"
is "time up, flutter test failed" 1 "$(code 'printf "00:01 +3: a\r00:02 +3 -1: b\r"; sleep 9')"
is "time up, flutter skipped and failed" 1 "$(code 'echo "00:02 +3 ~2 -1: b"; sleep 9')"
is "time up, vitest failed" 1 "$(code 'echo " FAIL  src/a.test.ts"; sleep 9')"
is "time up, bats failed" 1 "$(code 'echo "not ok 2 x"; sleep 9')"
is "time up, pytest failed" 1 "$(code 'echo "..F.. [ 10%]"; sleep 9')"
is "a name with fail in it is no failure" 0 "$(code 'echo "+1: does_not_fail"; sleep 9')"
is "the rest is named" 1 "$("$FIT" -t 1 -- bash -c 'echo "+3: a"; sleep 9' 2>&1 | grep -c 'run in CI')"
is "no test finished is said" 1 "$("$FIT" -t 1 -- sleep 9 2>&1 | grep -c 'NO test finished')"
is "no limit in CI" 0 "$(GITHUB_ACTIONS=true code 'sleep 1.5; true')"
is "a limit above the ceiling is not taken" 2 "$(
    rc=0; "$FIT" -t 60 -- true >/dev/null 2>&1 || rc=$?; echo "$rc")"
exit "$fails"

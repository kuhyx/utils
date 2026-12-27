#!/bin/bash
# Tests of fit.sh: what counts as a pass, a failure, and "the rest is for CI".
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
readonly FIT="$ROOT/gate_cap/fit.sh"
unset GITHUB_ACTIONS GATE_CAP_END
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
is "time up, flutter tests cut off by the limit" 0 "$(code 'trap "printf \"00:01 +3 -1: b - did not complete [E]\\n00:01 +3 -1: Some tests failed.\\n\"; exit 1" TERM; echo "00:01 +3: a"; sleep 9 & wait')"
is "time up, flutter failed before the cut" 1 "$(code 'trap "printf \"00:01 +3 -2: b - did not complete [E]\\n\"; exit 1" TERM; echo "00:01 +3 -1: a [E]"; sleep 9 & wait')"
CUT_LOAD='printf "+3 -1: loading b_test.dart [E]\\n  Bad state: Cannot close sink while adding stream.\\n+3 -2: loading c_test.dart [E]\\n  Bad state: Cannot close sink while adding stream.\\n"; exit 1'
is "time up, flutter files cut off while they loaded" 0 "$(code "trap '$CUT_LOAD' TERM; echo '+3: a'; sleep 9 & wait")"
is "time up, flutter failed before a file was cut off" 1 "$(code "trap '$CUT_LOAD' TERM; echo '+3 -1: a [E]'; echo '  Expected: 1'; sleep 9 & wait")"
is "time up, a flutter file does not compile" 1 "$(code 'printf "+0 -1: loading a_test.dart [E]\n  Failed to load \"a_test.dart\":\n"; sleep 9')"
is "time up, vitest failed" 1 "$(code 'echo " FAIL  src/a.test.ts"; sleep 9')"
is "time up, bats failed" 1 "$(code 'echo "not ok 2 x"; sleep 9')"
is "time up, pytest failed" 1 "$(code 'echo "..F.. [ 10%]"; sleep 9')"
is "a name with fail in it is no failure" 0 "$(code 'echo "+1: does_not_fail"; sleep 9')"
is "the rest is named" 1 "$("$FIT" -t 1 -- bash -c 'echo "+3: a"; sleep 9' 2>&1 | grep -c 'night run on the PC runs the other tests')"
is "no test finished is said" 1 "$("$FIT" -t 1 -- sleep 9 2>&1 | grep -c 'NO test finished')"
is "no limit in CI" 0 "$(GITHUB_ACTIONS=true code 'sleep 1.5; true')"
is "a limit above the ceiling is not taken" 2 "$(
    rc=0; "$FIT" -t 60 -- true >/dev/null 2>&1 || rc=$?; echo "$rc")"
# gate_cap.sh hands the end of its limit down as GATE_CAP_END.
is "no time left is said, and passes" "0 1" "$(
    rc=0; out="$(GATE_CAP_END=$((EPOCHSECONDS + 1)) "$FIT" -- bash -c 'exit 3' 2>&1)" || rc=$?
    echo "$rc $(grep -c 'used up the time' <<<"$out")")"
is "the box ends before the cap" 1 "$(
    s=$EPOCHSECONDS; GATE_CAP_END=$((s + 4)) "$FIT" -t 8 -- sleep 9 >/dev/null 2>&1
    echo $((EPOCHSECONDS - s < 5)))"
is "a broken end time changes nothing" 3 "$(GATE_CAP_END=soon code 'exit 3')"
exit "$fails"

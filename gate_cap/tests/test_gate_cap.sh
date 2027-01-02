#!/bin/bash
# Tests of gate_cap.sh and install.sh in a throwaway repo. The memory
# limits need user systemd.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
readonly ROOT CAP="$ROOT/gate_cap/gate_cap.sh" INSTALL="$ROOT/gate_cap/install.sh"
export UTILS_ROOT="$ROOT"
export OWASP_SHARE="${OWASP_SHARE:-$HOME/.local/share/owasp}" # the real scanners, not a download per test
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT
fails=0

is() { # NAME WANT GOT
    if [[ "$2" == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: want '$2', got '$3'"; fails=1; fi
}
code() { local rc=0; "$@" >/dev/null 2>&1 || rc=$?; echo "$rc"; }

is "stdin reaches the command" hi "$(echo hi | "$CAP" t -- cat)"
is "exit code is kept" 7 "$(code "$CAP" t -- bash -c 'exit 7')"
is "time limit fails the gate" 124 "$(GATE_CAP_SEC=1 code "$CAP" t -- sleep 30)"
# shellcheck disable=SC2016
is "the hooks learn when the time is up" 1 \
    "$("$CAP" t -- bash -c 'left=$((GATE_CAP_END - EPOCHSECONDS)); echo $((left >= 8 && left <= 10))')"
if systemctl --user show-environment >/dev/null 2>&1; then # a CI runner has none
    is "memory limit fails the gate" 137 \
        "$(GATE_CAP_MEM_MB=100 code "$CAP" t -- python3 -c 'bytearray(400 << 20)')"
    # shellcheck disable=SC2016
    limits='d=/sys/fs/cgroup$(cut -d: -f3 /proc/self/cgroup); echo $(cat $d/memory.max $d/memory.swap.max)'
    is "env cannot raise memory" "2147483648 0" "$(GATE_CAP_MEM_MB=9999 "$CAP" t -- bash -c "$limits")"
else
    echo "skip memory limits: no user systemd here"
fi

cd "$TMP"
git init -q .
git config user.email t@example.com
git config user.name t
cat >.pre-commit-config.yaml <<'Y'
repos:
  - repo: local
    hooks:
      - id: x
        name: x
        entry: ./hook.sh
        language: system
        always_run: true
        pass_filenames: false
Y
# shellcheck disable=SC2016
printf '#!/bin/bash\necho ran >>.git/runs\nsleep "${NAP:-0}"\n' >hook.sh
chmod +x hook.sh
pre-commit install >/dev/null
is "check sees a bare hook" 1 "$(code "$INSTALL" --check .)"
"$INSTALL" . >/dev/null
is "check accepts a capped hook" 0 "$(code "$INSTALL" --check .)"
git add -A
is "a fast commit goes through" 0 "$(code git commit -m a)"
pre-commit install >/dev/null
"$INSTALL" . >/dev/null
git commit -q --allow-empty -m b >/dev/null 2>&1
is "hooks run once after a new pre-commit install" 2 "$(wc -l <.git/runs)"
is "a slow commit is refused" 1 "$(NAP=30 GATE_CAP_SEC=2 code git commit --allow-empty -m c)"
is "the refused commit is not in the log" 2 "$(git rev-list --count HEAD)"

# No Dart gate is compiled here: scripts/tests/test_dart_gate.py does that.
export UTILS_GATE=python
# --all: a home with a repo of ours, one of somebody else, and a plain folder.
export HOME="$PWD/home" XDG_STATE_HOME="$PWD/state" PATH="$PWD/bin:$PATH"
mkdir -p home/src/plain home/src/theirs bin
printf '#!/bin/bash\necho tools >>"%s"\n' "$PWD/tools" >bin/pre-commit
chmod +x bin/pre-commit
git init -q home/src/ours
echo 'repos: []' >home/src/ours/.pre-commit-config.yaml
printf '#!/bin/bash\n' >home/src/ours/.git/hooks/pre-push
git -C home/src/theirs init -q
git -C home/src/theirs remote add origin https://github.com/Else/theirs.git
git -C home/src/theirs config core.hooksPath hooks
mkdir home/src/theirs/hooks
printf '#!/bin/bash\n' >home/src/theirs/hooks/pre-commit
is "check --all sees the bare hook" 1 "$(code "$INSTALL" --check --all)"
is "--all skips a plain folder and leaves their tracked hook" 0 "$(code "$INSTALL" --all)"
is "--all caps our hook" 0 "$(code "$INSTALL" --check --all)"
"$INSTALL" --all >/dev/null
is "the tools are installed once per config" 1 "$(wc -l <tools)"
echo '# more' >>home/src/ours/.pre-commit-config.yaml
"$INSTALL" --all >/dev/null
is "a changed config installs its tools again" 2 "$(wc -l <tools)"
is "a named folder that is no repo is an error" 1 "$(code "$INSTALL" home/src/plain)"
git -C home/src/ours config core.hooksPath hooks
mkdir home/src/ours/hooks
printf '#!/bin/bash\n' >home/src/ours/hooks/pre-commit
is "our tracked hook without a cap is an error" 1 "$(code "$INSTALL" --all)"
exit "$fails"

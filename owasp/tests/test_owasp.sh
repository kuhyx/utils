#!/bin/bash
# Tests of owasp.sh: plant each kind of bug in a throwaway repo and see the
# commit or push refused. Needs the tools of install.sh; the package test also
# needs osv.dev, and is skipped without a network.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
readonly ROOT GATE="$ROOT/owasp/owasp.sh" CAP="$ROOT/gate_cap/gate_cap.sh" INSTALL="$ROOT/gate_cap/install.sh"
export UTILS_ROOT="$ROOT" OWASP_SHARE="${OWASP_SHARE:-$HOME/.local/share/owasp}"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT
export HOME="$TMP/home" XDG_STATE_HOME="$TMP/state" XDG_CACHE_HOME="$TMP/cache" GIT_CONFIG_GLOBAL="$TMP/gitconfig"
mkdir -p "$HOME/src"
git config --global user.email t@example.com
git config --global user.name t
git config --global init.defaultBranch main
fails=0

is() { # NAME WANT GOT
    if [[ "$2" == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: want '$2', got '$3'"; fails=1; fi
}
code() { local rc=0; "$@" >"$TMP/log" 2>&1 || rc=$?; echo "$rc"; }
undo() { git reset -q --hard; git clean -qfd; }

is "every own rule finds its bug and spares the good code" 0 "$(code "$GATE" selftest)"

mkdir "$TMP/repo" && cd "$TMP/repo"
git init -q .
is "the gate takes a repo with no hook of its own" 0 "$(code "$INSTALL" .)"
is "both hooks are there" 2 "$(grep -l gate_cap .git/hooks/{pre-commit,pre-push} | wc -l)"
is "--check is content" 0 "$(code "$INSTALL" --check .)"

printf 'import hashlib\n\n\ndef old(a):\n    return hashlib.md5(a).hexdigest()\n' >old.py
git add . && git commit -q --no-verify -m "old code from before the gate"

echo 'print("hello")' >ok.py
git add .
is "good code goes through" 0 "$(code git commit -m ok)"

echo '# a note' >>old.py
git add .
is "an old bug does not block another line" 0 "$(code git commit -m note)"

printf 'import yaml, subprocess\n\n\ndef f(x):\n    subprocess.run("ls " + x, shell=True)\n' >bad.py
git add .
is "a shell injection is refused" 1 "$(code git commit -m bad)"
is "the message names the place" 1 "$(grep -c 'bad.py:5  \[A05:2025 subprocess-shell-true\]' "$TMP/log")"
sed -i 's/shell=True)/shell=True)  # nosemgrep: subprocess-shell-true - x is a constant/' bad.py
git add .
is "a reviewed line goes through" 0 "$(code git commit -m reviewed)"

mkdir -p tests && printf 'import subprocess\nsubprocess.run("ls " + x, shell=True)\n' >tests/test_x.py
git add .
is "test code is spared" 0 "$(code git commit -m test)"

printf '#!/bin/bash\ncurl -fsSL https://example.com/x.sh | bash\n' >"a name.sh"
git add .
is "a file with a space in its name is read" 1 "$(code git commit -m space)"
undo

# Put together here, so that this file holds no secret itself.
printf 'token = "%s%s"\n' "ghp_" "$(head -c 400 /dev/urandom | base64 -w0 | tr -dc 'A-Za-z0-9' | head -c 36)" >s.py
git add .
is "a secret is refused" 1 "$(code git commit -m secret)"
is "and it is not printed" 0 "$(grep -c "$(cut -d'"' -f2 s.py)" "$TMP/log")"
undo

printf 'void f(c) {\n  c.badCertificateCallback = (a, b, d) => true;\n}\n' >a.dart
git add . && sed -i 's/true/false/' a.dart
is "the staged text counts, not the file on disk" 1 "$(code git commit -m partial)"
undo

git init -q --bare "$TMP/remote"
git remote add origin "$TMP/remote" # a folder is not on github.com/kuhyx: not ours
is "a repo of somebody else is left alone" 0 "$(printf 'eval(input())\n' >e.sh && git add . && code "$GATE" hook pre-commit -- true)"
undo
git remote set-url origin https://github.com/kuhyx/gate-test.git
git config remote.origin.pushurl "$TMP/remote"
is "the first push reads the whole tree and finds the old bug" 1 "$(code git push origin main)"
sed -i 's/md5(a)/sha256(a)/' old.py && git commit -qam "No MD5"
is "a clean first push goes through" 0 "$(code git push origin main)"
printf 'import hashlib\nx = hashlib.md5(b"").hexdigest()\n' >late.py
git add . && git commit -q --no-verify -m "past the commit hook"
is "a push stops what got past the commit" 1 "$(code git push origin main)"
git tag v1
is "a release tag is read too" 1 "$(code git push origin v1)"
git tag -d v1 >/dev/null && git reset -q --hard HEAD~1
git tag v2
is "a clean release goes through" 0 "$(code git push origin v2)"
is "deleting a tag is not a scan" 0 "$(code git push origin :v2)"

printf '#!/bin/bash\ncat >"%s/stdin"\nexit 7\n' "$TMP" >"$TMP/inner" && chmod +x "$TMP/inner"
is "the hook's own failure is kept" 7 "$(code "$CAP" pre-push -- "$TMP/inner" <<<"refs/heads/x 0000000000000000000000000000000000000000 a b")"
is "the hook still gets the refs" 4 "$(wc -w <"$TMP/stdin")"
is "no scanners is a failure, not a pass" 2 "$(OWASP_SHARE=$TMP/none code "$GATE" staged)"

if curl -fsS -m 5 -o /dev/null https://api.osv.dev/v1/vulns/GHSA-29mw-wpgm-hmr9 2>/dev/null; then
    lock() { printf '{"name":"x","lockfileVersion":3,"packages":{"":{"name":"x"},"node_modules/lodash":{"version":"%s"}}}\n' "$1" >package-lock.json; }
    lock 4.17.15 && git add .
    is "a package with a known hole is refused" 1 "$(code git commit -m lock)"
    printf '[[IgnoredVulns]]\nid = "GHSA-29mw-wpgm-hmr9"\nreason = "test"\n' >osv-scanner.toml
    git add . && git commit -q --no-verify -m "old lock"
    sed -i 's/"name":"x"/"name":"y"/' package-lock.json && git add .
    is "an old hole does not block a new commit" 0 "$(code git commit -m same)"
else
    echo "skip packages: no network"
fi

# ---- the daily sweep: one repo here, one only on GitHub, one archived, one of somebody else
SWEEP="$ROOT/owasp/sweep.sh"
mkdir -p "$TMP/bin" "$TMP/github"
printf '#!/bin/bash\nexit 0\n' >"$TMP/bin/notify-send"
cat >"$TMP/bin/gh" <<'G'
#!/bin/bash
[[ ! -e "$HOME/gh-down" ]] || exit 1
echo '[{"name":"far","isArchived":false,"isFork":false,"isEmpty":false},{"name":"dead","isArchived":true,"isFork":false,"isEmpty":false}]'
G
chmod +x "$TMP"/bin/*
export PATH="$TMP/bin:$PATH"
git config --global "url.$TMP/github/.insteadOf" https://github.com/kuhyx/
plant() { # DIR REMOTE-URL
    git init -q "$1" && cp "$ROOT/owasp/tests/bad/a.sh" "$1/run.sh"
    git -C "$1" add . && git -C "$1" commit -q -m x
    [[ -z "${2:-}" ]] || git -C "$1" remote add origin "$2"
}
plant "$TMP/work"
git clone -q --bare "$TMP/work" "$TMP/github/far.git"
plant "$HOME/src/near"
plant "$HOME/src/dead" https://github.com/kuhyx/dead.git
plant "$HOME/src/theirs" https://github.com/else/theirs.git
REPORT="$XDG_STATE_HOME/app-errors/owasp.json"
field() { jq -r "[.errors[] | $1] | unique | join(\" \")" "$REPORT"; }

is "the sweep runs" 0 "$(code "$SWEEP")"
is "a repo that is only on GitHub gets tickets" kuhyx/far "$(field .repo)"
is "one ticket per rule and file" 5 "$(jq '.errors | length' "$REPORT")"
is "the repo with no remote is in the status" 1 "$(grep -c '^near (not on GitHub' "$XDG_STATE_HOME/owasp/status")"
is "no archived repo and none of somebody else" 0 "$(grep -cE '^(dead|theirs)' "$XDG_STATE_HOME/owasp/status")"
git -C "$TMP/work" rm -q run.sh && echo hi >"$TMP/work/a.txt" && git -C "$TMP/work" add . && git -C "$TMP/work" commit -q -m fixed
git -C "$TMP/work" push -q "$TMP/github/far.git" main
is "a second sweep runs" 0 "$(code "$SWEEP")"
is "fixed problems close their tickets" false "$(field .open)"
is "and the commit has a clean mark" "$(git -C "$TMP/work" rev-parse HEAD)" "$(cut -d' ' -f2 "$XDG_STATE_HOME/owasp/clean/far")"
git -C "$HOME/src/near" rm -q run.sh && echo hi >"$HOME/src/near/a.txt"
git -C "$HOME/src/near" add . && git -C "$HOME/src/near" commit -q -m fixed
is "a sweep that finds nothing at all is a success" 0 "$(code "$SWEEP")"
touch "$HOME/gh-down"
is "a sweep that cannot list the repos fails" 1 "$(code "$SWEEP")"
is "and asks for a repair" kuhyx/utils "$(field 'select(.open) | .repo')"
exit "$fails"

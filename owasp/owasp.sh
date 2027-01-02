#!/bin/bash
# ============================================================================
# owasp.sh: find OWASP Top 10:2025 problems in a change, before it is committed
# or pushed. See CLAUDE.md.
#
#   owasp.sh hook pre-commit|pre-push -- COMMAND...   the gate next to a git hook
#   owasp.sh staged                the staged change of the repo you are in
#   owasp.sh range BASE NEW        the lines that NEW has and BASE has not
#   owasp.sh tree REPO [REV]       every file of a commit (default HEAD), and
#                                  the secrets in all commits before it
#   owasp.sh selftest              prove that every own rule still finds its bug
#   owasp.sh status                what the last daily sweep found
#
# Exit 0 = nothing found, 1 = findings, 2 = a scanner could not run.
# Three scanners: gitleaks (secrets), opengrep (code), osv-scanner (packages).
# Only added lines and newly added package versions count, so old code does not
# block a commit; the daily sweep (sweep.sh) looks at all of it.
# ============================================================================
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

export GIT_OPTIONAL_LOCKS=0 SEMGREP_ENABLE_VERSION_CHECK=0 SEMGREP_SEND_METRICS=off
readonly ZERO=0000000000000000000000000000000000000000

# Test code and other people's code: a planted bug there is not our risk.
readonly NOT_OURS='(^|/)(vendor|third_party|node_modules|dist|build|evidence|addons/(gut|gdUnit4)|test|tests|testing|__tests__|spec|fixtures?|integration_test|testdata)/|\.min\.js$|\.g\.dart$|_(test|fixtures?)\.[a-z]+$|\.(test|spec)\.[a-z]+$|(^|/)(test_[^/]*|conftest)\.py$'
# Rules of a listed file that are not worth a stop.
readonly DENY='["insecure-hash-algorithm-sha1"]'
# Most upstream rules name the list of 2021; this is its place in that of 2025.
readonly SINCE_2021='{"A01":"A01:2025","A02":"A04:2025","A03":"A05:2025","A04":"A06:2025","A05":"A02:2025","A06":"A03:2025","A07":"A07:2025","A08":"A08:2025","A09":"A09:2025","A10":"A01:2025"}'
readonly LOCKS='(^|/)(pnpm-lock\.yaml|package-lock\.json|npm-shrinkwrap\.json|yarn\.lock|bun\.lock|uv\.lock|poetry\.lock|Pipfile\.lock|requirements[^/]*\.txt|Cargo\.lock|go\.mod|pubspec\.lock|Gemfile\.lock|composer\.lock|gradle\.lockfile|packages\.lock\.json)$'

TMP=""
cleanup() { [[ -z "$TMP" ]] || rm -rf -- "$TMP"; }
trap cleanup EXIT

say() { printf 'owasp: %s\n' "$*" >&2; }

# Seconds a scanner may take: under gate_cap.sh it stops 1 s before the cap does.
budget() {
    local left=900
    [[ -z "${GATE_CAP_END:-}" ]] || left=$((GATE_CAP_END - EPOCHSECONDS - 1))
    echo $((left > 1 ? left : 1))
}

need_tools() {
    have_tools && return 0
    say "the scanners are not installed here, so nothing was checked. Run once: $OWASP_HOME/install.sh"
    return 2
}

# ---- the change -------------------------------------------------------------
# SCOPE is the diff: "--cached", or "BASE NEW". NEW is empty for the index.
# The files land in $TMP/tree exactly as git keeps them: no smudge filter, no
# symlink that leads out of the folder.

git_diff() { git -c core.quotePath=false diff --no-ext-diff --no-color "${SCOPE[@]}" "$@"; }

# The copy is a work tree of its own, so this also works for a bare repo.
in_copy() { (cd "$TMP/tree" && git --git-dir="$GIT_ROOT" --work-tree="$TMP/tree" "$@"); }

export_files() { # reads NUL-separated paths
    in_copy -c core.symlinks=false -c core.autocrlf=false -c filter.lfs.smudge= -c filter.lfs.process= \
        -c filter.lfs.required=false checkout-index -q -f -z --stdin
}

prepare() {
    mkdir -p "$TMP/tree"
    git_diff --name-only -z --diff-filter=d >"$TMP/files" || return 2
    GIT_ROOT="$(git rev-parse --path-format=absolute --git-dir)" || return 2
    export_files <"$TMP/files" || return 2
    in_copy ls-files -z -- .semgrepignore '*osv-scanner.toml' | export_files || return 2
    if ((WHOLE)); then
        echo null >"$TMP/added.json"
    else
        git_diff -U0 --src-prefix=a/ --dst-prefix=b/ --diff-filter=d | awk '
            /^\+\+\+ b\// { file = substr($0, 7); sub(/\t$/, "", file); next }
            /^@@ / { split($3, at, /[+,]/); n = (at[3] == "" ? 1 : at[3]); if (n > 0) print file "\t" at[2] "\t" at[2] + n - 1 }
        ' | jq -Rn '[inputs | split("\t") | {f: .[0], a: (.[1] | tonumber), b: (.[2] | tonumber)}]
            | group_by(.f) | map({key: .[0].f, value: map([.a, .b])}) | from_entries' >"$TMP/added.json"
    fi
}

# ---- the scanners: each writes findings to $TMP/<name>.out as JSON lines ----
# {tool, rule, owasp, path, line, text, hard}

secrets() {
    local rc=0 how=(--staged)
    [[ -z "$NEW" ]] || how=(--log-opts="$LEAK_RANGE")
    timeout "$(budget)" gitleaks git "${how[@]}" --exit-code 3 --no-banner --redact --log-level error \
        --report-format json --report-path "$TMP/leaks.json" . >&2 || rc=$?
    ((rc == 0 || rc == 3)) || { say "gitleaks failed ($rc)"; return 2; }
    jq -c '.[]? | {tool: "secret", rule: .RuleID, owasp: "A04:2025", path: .File, line: .StartLine,
        text: .Description, id: .Fingerprint}' "$TMP/leaks.json"
}

code() {
    local rc=0
    (cd "$TMP/tree" && timeout "$(budget)" "$OPENGREP" scan --quiet --jobs 3 --timeout 5 --no-git-ignore \
        --max-target-bytes 1500000 --config "$RULES" --config "$OWASP_HOME/custom" \
        --json --output "$TMP/code.json" .) >"$TMP/code.log" 2>&1 || rc=$?
    ((rc != 124)) || return 124
    ((rc == 0)) || { tail -n 5 "$TMP/code.log" >&2; say "opengrep failed ($rc)"; return 2; }
    jq -c --slurpfile added "$TMP/added.json" --arg skip "$NOT_OURS" --argjson deny "$DENY" --argjson now "$SINCE_2021" '
        .results[] | .path |= ltrimstr("./")
        | (.check_id | split(".") | last) as $rule | .path as $path
        | ([.extra.metadata.owasp] | flatten | map(tostring)) as $top | .start.line as $from | .end.line as $to
        | select(.extra.severity != "INFO" and ($path | test($skip) | not) and ($deny | index($rule) | not))
        | select($added[0] == null or any($added[0][$path][]?; .[0] <= $to and .[1] >= $from))
        | {tool: "code", rule: $rule, owasp: ($top | (map(select(test("2025"))) | first | .[0:8]?) // (map(select(test("2021"))) | first | $now[.[0:3]?]) // "A06:2025"),
           path: $path, line: $from, text: (.extra.message | gsub("\\s+"; " ") | .[0:220])}' "$TMP/code.json" |
        sort -u
}

# packages FILE: the vulnerable packages of a lock file as JSON lines, or 2.
packages() {
    local rc=0
    timeout "$(budget)" "$OSV" scan source --no-resolve --allow-no-lockfiles --lockfile "$1" --format json \
        --output-file "$1.osv" >"$1.log" 2>&1 || rc=$?
    ((rc != 124)) || return 124
    ((rc == 0 || rc == 1)) || { tail -n 2 "$1.log" >&2; return 2; }
    jq -c 'def num: split("[^0-9]+"; "") | map(select(. != "") | tonumber);
        .results[]?.packages[]? | .package as $p
        | [.vulnerabilities[] | {id, fixed: [.affected[]? | select(.package.name == $p.name) | .ranges[]?
            | select(.type != "GIT") | .events[]?.fixed // empty | select(num > ($p.version | num))]}] as $v
        | {name: $p.name, version: $p.version, ids: ($v | map(.id)),
           fixed: ($v | map(.fixed[]) | unique), bad: any($v[]; .id | startswith("MAL-"))}' "$1.osv"
}

deps() {
    local path old
    while IFS= read -r -d '' path; do
        [[ "$path" =~ $LOCKS && ! "$path" =~ $NOT_OURS && -f "$TMP/tree/$path" ]] || continue
        old="$TMP/old/$path"
        mkdir -p "${old%/*}"
        : >"$old.found"
        if ((!WHOLE)) && git show "$BASE:$path" >"$old" 2>/dev/null; then
            packages "$old" >"$old.found" &
        fi
        local rc=0
        packages "$TMP/tree/$path" >"$old.new" || rc=$?
        wait
        ((rc == 0)) || return "$rc"
        jq -c --arg path "$path" --slurpfile old "$old.found" '
            {name, version} as $k | select(any($old[]; {name, version} == $k) | not)
            | select(.bad or (.fixed | length > 0))
            | {tool: "package", rule: .ids[0], owasp: "A03:2025", path: $path, line: 1, pkg: "\(.name) \(.version)",
               text: "\(.name) \(.version): \(.ids[0:4] | join(", ")); " +
                 (if .bad then "MALICIOUS, take it out" else "fixed in \(.fixed | join(" or "))" end)}' "$old.new" || return 2
    done <"$TMP/files"
}

# ---- one run ----------------------------------------------------------------

# scan: set SCOPE, BASE, NEW, WHOLE and LEAK_RANGE first. Findings go to stdout.
# A scanner that had no time left is not a pass in silence: it says so, and
# secrets never get that way out.
scan() {
    local part rc bad=0
    prepare || { say "cannot read the change"; return 2; }
    [[ -s "$TMP/files" ]] || return 0
    declare -A pid
    for part in secrets code deps; do
        "$part" >"$TMP/$part.out" &
        pid[$part]=$!
    done
    for part in secrets code deps; do
        rc=0
        wait "${pid[$part]}" || rc=$?
        ((rc == 0)) && continue
        if [[ "$part" == deps ]]; then
            say "WARNING: packages were NOT checked (no answer from osv.dev); the daily sweep checks them"
            owe
        elif [[ "$part" == code && $rc == 124 ]]; then
            say "WARNING: the code scan did not end in time, so it goes on in the background"
            owe
        else
            say "the $part scan did not end well ($rc)"
            bad=2
        fi
    done
    cat "$TMP"/{secrets,code,deps}.out
    return "$bad"
}

# owe: a full scan of this repo starts soon, outside the time limit of a hook.
owe() {
    [[ -n "${GATE_CAP_END:-}" ]] || return 0
    systemd-run --user --quiet --collect --on-active=60 --property=Nice=19 --unit="owasp-owed-$$" \
        "$OWASP_HOME/sweep.sh" "$(git rev-parse --show-toplevel)" >/dev/null 2>&1 || true
}

show() { # reads findings; 1 when there is one
    local found
    found="$(cat)"
    [[ -n "$found" ]] || return 0
    jq -r '"  \(.path):\(.line)  [\(.owasp) \(.rule)]\n      \(.text)"' <<<"$found" >&2
    say "$(wc -l <<<"$found") problem(s) of the OWASP Top 10:2025. Fix them."
    say "Only for a reviewed false alarm, with the reason next to it: code 'nosemgrep: <rule>' in a comment"
    say "on that line, secret 'gitleaks:allow', package an [[IgnoredVulns]] entry in osv-scanner.toml."
    return 1
}

run() { # SCOPE... ; uses BASE NEW WHOLE LEAK_RANGE
    SCOPE=("$@")
    TMP="$(mktemp -d)"
    local rc=0
    scan >"$TMP/all" || rc=$?
    if [[ "${OWASP_JSON:-}" ]]; then
        cat "$TMP/all"
    else
        show <"$TMP/all" || rc=$((rc ? rc : 1))
    fi
    cleanup
    return "$rc"
}

empty_tree() { git hash-object -t tree --stdin </dev/null; }

staged() {
    need_tools || return
    local index head
    cd "$(git rev-parse --show-toplevel)"
    head="$(git rev-parse -q --verify HEAD)" || head="$(empty_tree)"
    # A copy, so that a hook that stages a formatted file cannot change it midway.
    index="$(mktemp)"
    cp -- "${GIT_INDEX_FILE:-$(git rev-parse --git-path index)}" "$index" 2>/dev/null || { rm -f -- "$index"; return 0; }
    export GIT_INDEX_FILE="$index"
    local rc=0
    BASE="$head" NEW="" WHOLE=0 LEAK_RANGE="" run --cached || rc=$?
    rm -f -- "$index"
    return "$rc"
}

range() { # BASE NEW [LEAK_RANGE]
    need_tools || return
    local index rc=0 whole=0 empty
    empty="$(empty_tree)"
    [[ "$1" != "$empty" ]] || whole=1
    index="$(mktemp -u)"
    export GIT_INDEX_FILE="$index"
    git read-tree "$2" || { say "cannot read the commit $2"; return 2; }
    BASE="$1" NEW="$2" WHOLE=$whole LEAK_RANGE="${3:-$2 --not $1}" run "$1" "$2" || rc=$?
    rm -f -- "$index"
    return "$rc"
}

# ---- git hooks --------------------------------------------------------------

clean_mark() { # the newest commit the sweep found clean, when NEW builds on it
    local mark id sha
    mark="$STATE/clean/$(repo_name .)"
    [[ -f "$mark" ]] || return 1
    read -r id sha <"$mark"
    [[ "$id" == "$GATE_ID" ]] && git merge-base --is-ancestor "$sha" "$1" 2>/dev/null && echo "$sha"
}

# A branch: the commits that no remote has. A tag is a release: everything since
# the last commit that the sweep found clean, or the whole tree.
pushed() { # reads the ref lines of git
    local ref sha remote base rc=0 one
    while read -r ref sha _ remote; do
        [[ "$sha" != "$ZERO" ]] || continue
        one=0
        if [[ "$ref" == refs/tags/* ]]; then
            base="$(clean_mark "$sha^{commit}")" || base="$(empty_tree)"
        elif [[ "$remote" != "$ZERO" ]] && git cat-file -e "$remote^{commit}" 2>/dev/null; then
            base="$(git merge-base "$remote" "$sha")" || base="$(empty_tree)"
        else
            [[ -n "$(git rev-list -n 1 "$sha" --not --remotes)" ]] || continue
            base="$(git merge-base "$sha" refs/remotes/origin/HEAD 2>/dev/null)" || base="$(empty_tree)"
        fi
        (range "$base" "$sha^{commit}" "$sha --not --remotes") || one=$?
        ((one <= rc)) || rc=$one
    done
    return "$rc"
}

hook() { # LABEL -- COMMAND...
    local label="$1" dir rc=0 gate=0 pid
    shift 2
    if ! ours .; then exec "$@"; fi
    dir="$(mktemp -d)"
    if [[ "$label" == pre-push ]]; then
        cat >"$dir/refs"
        ("$0" pushed <"$dir/refs") >"$dir/log" 2>&1 &
        pid=$!
        "$@" <"$dir/refs" || rc=$?
    else
        "$0" staged >"$dir/log" 2>&1 </dev/null &
        pid=$!
        "$@" || rc=$?
    fi
    wait "$pid" || gate=$?
    cat "$dir/log" >&2
    rm -rf -- "$dir"
    return $((rc ? rc : gate))
}

# ---- proof ------------------------------------------------------------------

selftest() {
    need_tools || return
    local ids found rc=0
    TMP="$(mktemp -d)"
    ids="$(sed -n 's/^ *- id: *//p' "$OWASP_HOME"/custom/*.yaml | sort -u)"
    for dir in bad good; do
        (cd "$OWASP_HOME/tests/$dir" && "$OPENGREP" scan --quiet --no-git-ignore --config "$OWASP_HOME/custom" \
            --json --output "$TMP/$dir.json" .) >/dev/null 2>&1 || { say "opengrep failed"; return 2; }
    done
    found="$(jq -r '.results[].check_id | split(".") | last' "$TMP/bad.json" | sort -u)"
    found="$(comm -23 <(echo "$ids") <(echo "$found"))"
    [[ -z "$found" ]] || { say "rules that find nothing any more: $found"; rc=1; }
    found="$(jq -r '.results[] | "\(.path):\(.start.line) \(.check_id | split(".") | last)"' "$TMP/good.json")"
    [[ -z "$found" ]] || { say "false alarms: $found"; rc=1; }
    return "$rc"
}

main() {
    local command="${1:-}"
    shift || true
    case "$command" in
        hook) hook "$@" ;;
        staged) staged ;;
        pushed) pushed ;;
        range) range "$(git rev-parse "$1^{commit}")" "$(git rev-parse "$2^{commit}")" ;;
        tree) cd "$1" && range "$(empty_tree)" "$(git rev-parse "${2:-HEAD}^{commit}")" "${3:-${2:-HEAD}}" ;;
        selftest) selftest ;;
        status) cat "$STATE/status" 2>/dev/null || say "no sweep has run yet" ;;
        *) sed -n '3,14s/^# \{0,1\}//p' "${BASH_SOURCE[0]}" >&2; exit 2 ;;
    esac
}

main "$@"

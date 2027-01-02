#!/bin/bash
# ============================================================================
# sweep.sh [REPO...]: look for OWASP Top 10:2025 problems in ALL code of all
# repos of kuhyx, once a day (owasp-sweep.timer). REPO = a folder, for one repo.
#
# The hooks see only what is new in a change. This finds the rest:
#   - a hole that became known today in a package that is in use for a year
#   - a repo with no clone here, and what came in past the hooks
# It takes each repo in ~/src and ~/.claude, and a bare clone of each other repo
# on GitHub. It reads commits only, never a working folder, and changes nothing.
#
# Findings go to ~/.local/state/app-errors/owasp.json. The board (todoImplementer
# DOCS-errors.md) turns each into a ticket that fixes itself: patch, tests, push.
# A repo with no GitHub remote has no ticket, so a desktop note names it.
# ============================================================================
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

readonly CLONES="${XDG_CACHE_HOME:-$HOME/.cache}/owasp/clones"
readonly REPORT="${XDG_STATE_HOME:-$HOME/.local/state}/app-errors/owasp.json"
readonly FOUND="$STATE/found"
TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT

# scan_repo DIR: its findings go to $FOUND/<name>.jsonl. 1 = could not be read.
scan_repo() {
    local dir="$1" name rev sha mark="" seen="" rc=0
    name="$(repo_name "$dir")"
    if git -C "$dir" remote get-url origin >/dev/null 2>&1; then
        timeout 300 git -C "$dir" fetch -q origin 2>"$TMP/log" || { echo "$name: no fetch: $(tail -n 1 "$TMP/log")" >&2; return 1; }
        git -C "$dir" remote set-head origin --auto >/dev/null 2>&1 || true
        rev=refs/remotes/origin/HEAD
    else
        rev=HEAD
    fi
    sha="$(git -C "$dir" rev-parse -q --verify "$rev^{commit}")" || { echo "$name: no commits"; return 0; }
    mark="$STATE/clean/$name"
    [[ ! -f "$STATE/secrets/$name" ]] || seen="$(<"$STATE/secrets/$name")"
    git -C "$dir" cat-file -e "$seen^{commit}" 2>/dev/null || seen=""
    OWASP_JSON=1 "$OWASP_HOME/owasp.sh" tree "$dir" "$sha" "$sha${seen:+ --not $seen}" >"$TMP/new" 2>"$TMP/log" || rc=$?
    if ((rc > 1)) || grep -q WARNING "$TMP/log"; then
        echo "$name: not scanned: $(grep owasp: "$TMP/log" | tail -n 1)" >&2
        return 1
    fi
    # A secret stays in the list until somebody settles it: it is in the history.
    mkdir -p "$FOUND" "$STATE/clean" "$STATE/secrets"
    { jq -c 'select(.tool == "secret")' "$FOUND/$name.jsonl" 2>/dev/null || true; cat "$TMP/new"; } |
        jq -c --rawfile allow <(git -C "$dir" show "$sha:.gitleaksignore" 2>/dev/null || true) \
            --arg repo "$name" --argjson local "$([[ "$rev" == HEAD ]] && echo true || echo false)" '
            select(.tool != "secret" or (.id as $id | $allow | split("\n") | index($id) | not))
            | . + {repo: $repo, local: $local}' | sort -u >"$TMP/found" ||
        { echo "$name: the findings could not be read" >&2; return 1; }
    mv -f -- "$TMP/found" "$FOUND/$name.jsonl"
    echo "$sha" >"$STATE/secrets/$name"
    if [[ -s "$FOUND/$name.jsonl" ]]; then rm -f -- "$mark"; else echo "$GATE_ID $sha" >"$mark"; fi
}

# Every repo of ours once: the folders here, then what is only on GitHub.
repos() { # fills DIRS and NAMES
    local dir name list
    list="$(gh repo list kuhyx --limit 1000 --json name,isArchived,isFork,isEmpty)" || return 1
    jq -r '.[] | select(.isArchived) | .name' <<<"$list" >"$TMP/archived"
    for dir in "$HOME"/src/*/ "$HOME/.claude/"; do
        dir="${dir%/}"
        [[ -e "$dir/.git" ]] && ours "$dir" || continue
        name="$(repo_name "$dir")"
        [[ -z "${NAMES[$name]:-}" ]] && ! grep -qxF -- "$name" "$TMP/archived" || continue
        NAMES[$name]=1
        DIRS+=("$dir")
    done
    mkdir -p "$CLONES"
    while read -r name; do
        [[ -z "${NAMES[$name]:-}" ]] || continue
        NAMES[$name]=1
        dir="$CLONES/$name.git"
        if [[ ! -d "$dir" ]]; then
            git init -q --bare "$dir" && git -C "$dir" remote add origin "https://github.com/kuhyx/$name.git"
        fi
        DIRS+=("$dir")
    done < <(jq -r '.[] | select((.isArchived or .isFork or .isEmpty) | not) | .name' <<<"$list")
}

# One ticket per lock file, per rule and file, and per secret.
report() { # BROKEN: one line per repo that could not be read
    mkdir -p "${REPORT%/*}"
    [[ -s "$REPORT" ]] || echo '{"version":1,"errors":[]}' >"$REPORT"
    cat "$FOUND"/*.jsonl 2>/dev/null | jq -s --arg now "$(date -u +%FT%TZ)" --arg broken "$1" --slurpfile old "$REPORT" '
        def record($repo; $sig; $kind; $message; $n): {
            app: ($repo | ascii_downcase | gsub("[^a-z0-9_-]"; "-") | ltrimstr("-")), repo: "kuhyx/\($repo)",
            signature: ($sig | gsub("\\s"; "_")), kind: $kind, message: ($message | .[0:900]), count: $n,
            last_seen: $now, build: 0, open: true};
        (([.[] | select(.local | not)] | group_by([.repo, .tool, .path, (if .tool == "package" then "" else .rule end)]) | map(.[0] as $f
            | if $f.tool == "package" then
                record($f.repo; "owasp-packages-\($f.path)"; "owasp.package"; "\($f.path) locks \(length) package(s) with a known security hole (\($f.owasp)). Update each to the fixed version, run the tests, and check with `~/src/utils/owasp/owasp.sh tree .`: \(map(.text) | join("; "))"; length)
              elif $f.tool == "code" then
                record($f.repo; "owasp-\($f.rule)-\($f.path)"; "owasp.code"; "\($f.path) line(s) \(map(.line | tostring) | join(", ")): \($f.owasp) \($f.rule): \($f.text) Fix it at the source; only when no outside data can reach it, add `nosemgrep: \($f.rule)` with the reason on that line. Check with `~/src/utils/owasp/owasp.sh tree .`"; length)
              else
                record($f.repo; "owasp-secret-\($f.rule)-\($f.path)"; "owasp.secret"; "\($f.path) has or had a secret (\($f.rule), \($f.id)). Take it out of the current files and read it from the environment. kuhy must revoke it himself: the history keeps it. Once settled, or when it is no secret, put the id in .gitleaksignore. Never print the value."; length)
              end))
         + (if $broken == "" then [] else [record("utils"; "owasp-sweep-broken"; "owasp.broken"; "the daily OWASP sweep (owasp/sweep.sh) could not read: \($broken)"; 1)] end)) as $new
        | ($old[0].errors | map({key: "\(.app):\(.signature)", value: .}) | from_entries) as $before
        | ($new | map("\(.app):\(.signature)")) as $keys
        | {version: 1, errors: (($new | map(. + {first_seen: ($before["\(.app):\(.signature)"].first_seen // $now)}))
            + [$before | to_entries[] | select(.value.open and (.key as $k | $keys | index($k) | not)) | .value + {open: false}])}
    ' >"$TMP/report"
    mv -f -- "$TMP/report" "$REPORT"
}

status() { # BROKEN
    {
        date '+OWASP Top 10:2025, state of %F %R'
        cat "$FOUND"/*.jsonl 2>/dev/null | jq -rs 'group_by(.repo)[] | "\(.[0].repo)\(if .[0].local then " (not on GitHub: no ticket)" else "" end): \(group_by(.tool) | map("\(length) \(.[0].tool)") | join(", "))"'
        echo "$(find "$STATE/clean" -type f 2>/dev/null | wc -l) repos are clean"
        [[ -z "$1" ]] || printf 'NOT SCANNED:\n%s\n' "$1"
    } >"$STATE/status"
}

main() {
    local dir broken="" all=0 name file
    declare -A NAMES=()
    DIRS=()
    have_tools || "$OWASP_HOME/install.sh"
    mkdir -p "$STATE" "$FOUND"
    exec 9>"$STATE/lock"
    flock 9
    if (($#)); then
        for dir in "$@"; do ours "$dir" && DIRS+=("$dir"); done
    else
        all=1
        "$OWASP_HOME/owasp.sh" selftest 2>"$TMP/log" || broken+="the own rules: $(tail -n 1 "$TMP/log")"$'\n'
        repos || broken+="the list of repos on GitHub"$'\n'
    fi
    for dir in "${DIRS[@]}"; do
        scan_repo "$dir" 2> >(tee "$TMP/why" >&2) || broken+="$(sleep 0.1; cat "$TMP/why")"$'\n'
    done
    if ((all)) && [[ -s "$TMP/archived" || ${#NAMES[@]} -gt 0 ]]; then
        for file in "$FOUND"/*.jsonl; do # a repo that is gone or archived
            name="${file##*/}"
            [[ ! -f "$file" || -n "${NAMES[${name%.jsonl}]:-}" ]] || rm -f -- "$file" "$STATE/clean/${name%.jsonl}"
        done
    fi
    broken="${broken%$'\n'}"
    report "$broken"
    status "$broken"
    cat "$STATE/status"
    name="$(grep 'no ticket' "$STATE/status" | cut -d' ' -f1 | paste -sd' ' || true)"
    if ((all)) && [[ -n "$name" ]]; then
        notify-send -a owasp "OWASP" "$name" 2>/dev/null || true
    fi
    [[ -z "$broken" ]]
}

main "$@"

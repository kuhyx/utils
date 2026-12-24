#!/bin/bash

# ============================================================================
# gate_stamp.sh — prove the tree being pushed passed the local gate, in ~1 s.
#
# The pre-push stage used to re-run every suite (clean-venv pytest, pre-commit
# --all-files, flutter/vitest coverage) on every push: 10+ minutes under the
# resource cap, and OOM-killed twice on 2026-09-20. All of that had already run
# minutes earlier in finish_auto.sh's gate. So the gate now leaves a receipt:
# the tree hash it passed on, in $GIT_DIR/gate-stamp. pre-push only compares
# the pushed commit's tree against that receipt and never runs anything heavy.
#
#   check              pre-push hook: exit 0 when the pushed tree is stamped
#                      (or differs from a stamped one only by a licence text);
#                      with no stamp it tests the pushed changes in 7 s, or
#                      refuses when scripts/test_changed.sh cannot do that
#   write [--dirty-ok] record HEAD^{tree} — for finish_auto.sh, right after its
#                      gate + commit; refuses a dirty tree unless told the gate
#                      saw the working copy (narrow staging leaves other files)
#   full               run the repo's manual-stage hooks (the old pre-push set)
#                      on --all-files in ONE call, then write; >60 s in the
#                      bigger repos, so prefer the split form below
#   full --list        print the manual-stage hook ids, one per line
#   step <hook-id>     run one manual-stage hook on --all-files and record
#                      "<HEAD^{tree}> <id>" in $GIT_DIR/gate-steps; once every
#                      id from `full --list` is recorded for the current tree,
#                      write the stamp exactly as `write` does. Each call stays
#                      under the 60 s per-command cap:
#                        for id in $(gate_stamp.sh full --list); do
#                            gate_stamp.sh step "$id"; done   # one per call
#   steps [-j N]       run every id not yet recorded for HEAD's tree, as
#                      `step` would, but side by side: the first id from
#                      `full --list` alone (by convention it builds what the
#                      rest share, e.g. the clean venv), then the rest N at a
#                      time (default: all at once). Logs go to
#                      $GIT_DIR/gate-logs/<tree>/<id>.log; a summary with each id's
#                      time and the tail of every failure's log is printed.
#                      Whole run takes as long as the slowest step, so run
#                      it in the background where a 60 s cap applies.
#
# Manual-stage ids come from scripts/gate_stamp_hooks.py (PyYAML under
# /usr/bin/python3), which parses .pre-commit-config.yaml.
#
# The heavy suites still run in CI on every push; this only decides whether a
# tree may leave the machine, not whether it is fully green.
# ============================================================================

set -euo pipefail

SCRIPT_NAME="$(basename "$0")"
readonly SCRIPT_NAME
# Resolved before main() cd's to the toplevel, so a relative $0 still works.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
readonly HOOKS_HELPER="$SCRIPT_DIR/gate_stamp_hooks.py"
# `steps` re-runs this file as `step <id>` once per id.
SELF="$SCRIPT_DIR/$(basename "${BASH_SOURCE[0]}")"
readonly SELF
# How much of the files all worktrees share is kept: trees, step records.
readonly KEEP_STAMPS=20 KEEP_STEPS=500
# A `git diff-tree --name-status` line of an added or edited licence text.
readonly LICENCE_CHANGE=$'^[AM]\t(LICEN[CS]E|COPYING)(\\.(md|txt))?$'

usage() {
    echo "Usage: $SCRIPT_NAME check | write [--dirty-ok] | full [--list] | step <hook-id> | steps [-j N]"
    exit 2
}

stamp_path() {
    # --git-common-dir (not --git-dir): stamps must be visible to every
    # worktree of the same repo. finish_auto.sh's `write` runs from whatever
    # worktree happens to be current; a pre-push `check` runs in any linked
    # worktree. --git-dir is per-worktree (.../worktrees/<name>/) so a stamp
    # written from one worktree was invisible to a check run from another --
    # the nolimit.red "no stamp" push rejection. --git-common-dir is the
    # shared repo root (.../.git) for all worktrees.
    printf '%s/gate-stamp\n' "$(git rev-parse --git-common-dir)"
}

steps_path() {
    printf '%s/gate-steps\n' "$(git rev-parse --git-common-dir)"
}

tree_of() {
    git rev-parse --verify --quiet "$1^{tree}"
}

# One line per stamped tree, newest first: worktrees share the file, and one
# stamping between another's gate and push must not undo that gate. First
# field of a line is the tree hash; the rest is for humans.
stamped_tree() {
    local path tree
    path="$(stamp_path)"
    [[ -f "$path" ]] || return 0
    read -r tree _ < "$path"
    printf '%s\n' "$tree"
}

is_stamped() {
    grep -qs -- "^$1 " "$(stamp_path)"
}

# Prints the stamped tree that $1 differs from only by licence texts at the
# top level, added or edited. No suite reads them, so its gate covers $1 too.
# Any other path, a deleted licence or one turned into a symlink: no match.
stamped_but_licence() {
    local stamped changes
    while read -r stamped _; do
        changes="$(git diff-tree -r --no-renames --name-status "$stamped" "$1" 2>/dev/null)" || continue
        [[ -n "$changes" ]] || continue
        if ! grep -Evq "$LICENCE_CHANGE" <<<"$changes"; then
            printf '%s\n' "$stamped"
            return 0
        fi
    done < <(cat "$(stamp_path)" 2>/dev/null)
    return 1
}

# can_test_changed: the repo's scripts/test_changed.sh takes the commit to
# compare with (TEST_CHANGED_BASE), so it can test commits, not only edits.
can_test_changed() {
    grep -qs TEST_CHANGED_BASE "$(git rev-parse --show-toplevel)/scripts/test_changed.sh"
}

# test_changed REF: test what the pushed commits change, for as long as a push
# may take (gate_cap/fit.sh). This replaced "refuse until every ci-mirror step
# ran here", which was minutes of CI repeated on a laptop (kuhy, 2026-12-24:
# no gate over 10 s). CI still runs every suite in full on each push.
test_changed() {
    local ref="$1" base
    # A new branch has no remote commit: compare with the default branch.
    base="${PRE_COMMIT_FROM_REF:-}"
    if [[ -z "$base" || "$base" =~ ^0+$ ]]; then base=origin/HEAD; fi
    base="$(git merge-base "$base" "$ref" 2>/dev/null)" ||
        base="$(git rev-parse --verify --quiet "$ref^")" || base="$ref"
    echo "gate-stamp: no stamp, so the changes since ${base:0:12} are tested"
    TEST_CHANGED_BASE="$base" "$SCRIPT_DIR/../gate_cap/fit.sh" -t 7 -- \
        "$(git rev-parse --show-toplevel)/scripts/test_changed.sh"
}

cmd_check() {
    # pre-commit consumes the hook's stdin and exports the ref being pushed;
    # a manual run has neither, so fall back to HEAD.
    local ref="${PRE_COMMIT_TO_REF:-HEAD}"
    local tree stamped
    tree="$(tree_of "$ref")" || {
        echo "$SCRIPT_NAME: cannot resolve $ref^{tree}" >&2
        exit 1
    }
    stamped="$(stamped_tree)"
    if is_stamped "$tree"; then
        echo "gate-stamp: tree ${tree:0:12} passed the local gate"
        return 0
    fi
    local covered
    if covered="$(stamped_but_licence "$tree")"; then
        echo "gate-stamp: tree ${tree:0:12} is the gated ${covered:0:12} plus a licence text"
        return 0
    fi
    if can_test_changed; then
        test_changed "$ref"
        return
    fi
    {
        echo "gate-stamp: tree ${tree:0:12} of $ref has NOT passed the local gate"
        if [[ -n "$stamped" ]]; then
            echo "  stamped tree is ${stamped:0:12} — something was committed after the gate"
        else
            echo "  no stamp in $(stamp_path)"
        fi
        echo "  Either: ~/.claude/scripts/finish_auto.sh   (gate + commit + push)"
        echo "  or:     scripts/check_gate_stamp.sh full --list   (manual-stage hook ids), then"
        echo "          scripts/check_gate_stamp.sh step <id>     once per id, one call each;"
        echo "          the last passing step stamps the tree, then push again"
        echo "  or:     scripts/check_gate_stamp.sh steps [-j N]  (all missing ids side by side;"
        echo "          as long as the slowest step, so run it in the background)"
    } >&2
    exit 1
}

cmd_write() {
    local dirty_ok=0
    [[ "${1:-}" == "--dirty-ok" ]] && dirty_ok=1
    local dirty
    dirty="$(git status --porcelain --untracked-files=no)"
    if [[ -n "$dirty" && $dirty_ok -eq 0 ]]; then
        echo "$SCRIPT_NAME: working tree differs from HEAD — the gate ran on" >&2
        echo "  content that is not what HEAD holds. Commit first, then stamp." >&2
        exit 1
    fi
    local tree
    tree="$(tree_of HEAD)"
    local path others stamp_fd
    path="$(stamp_path)"
    exec {stamp_fd}>"$path.lock"
    flock "$stamp_fd"
    others="$(grep -sv -- "^$tree " "$path" | head -n $((KEEP_STAMPS - 1)) || true)"
    {
        printf '%s %s %s\n' "$tree" "$(date -Is)" "$SCRIPT_NAME"
        [[ -z "$others" ]] || printf '%s\n' "$others"
    } > "$path.tmp"
    mv -f "$path.tmp" "$path"
    exec {stamp_fd}>&-
    echo "gate-stamp: recorded tree ${tree:0:12} for $(git rev-parse --short HEAD)"
    if [[ -n "$dirty" ]]; then
        echo "  (worktree also holds $(wc -l <<<"$dirty") uncommitted tracked change(s) the gate saw)"
    fi
}

manual_ids() {
    /usr/bin/python3 "$HOOKS_HELPER" .pre-commit-config.yaml
}

cmd_full() {
    if [[ "${1:-}" == "--list" ]]; then
        manual_ids
        return 0
    fi
    [[ $# -eq 0 ]] || usage
    echo "gate-stamp: hint: split this into <60 s calls with 'full --list' + 'step <hook-id>'"
    echo "gate-stamp: running the manual-stage hooks on all files (the old pre-push set)"
    pre-commit run --hook-stage manual --all-files
    cmd_write
}

# Refusals exit 2 (usage-class), unlike write's exit 1: nothing was run.
step_refuse() {
    echo "$SCRIPT_NAME step: $*" >&2
    exit 2
}

cmd_step() {
    [[ $# -eq 1 && -n "$1" ]] || usage
    local hook="$1" ids
    ids="$(manual_ids)"
    grep -Fxq -- "$hook" <<<"$ids" \
        || step_refuse "'$hook' is not a manual-stage hook (see: $SCRIPT_NAME full --list)"
    [[ -z "$(git status --porcelain --untracked-files=no)" ]] \
        || step_refuse "working tree differs from HEAD — commit first, then run steps."
    local tree key
    tree="$(tree_of HEAD)"
    key="$(input_key "$hook")"
    if [[ -n "$key" ]] && grep -Fxqs -- "$hook $key" "$(green_path)"; then
        echo "gate-stamp: '$hook' skipped: its inputs (key ${key:0:12}) already passed"
    else
        pre-commit run --hook-stage manual "$hook" --all-files
        [[ -z "$key" ]] || record_green "$hook" "$key"
    fi
    [[ -z "$(git status --porcelain --untracked-files=no)" && "$(tree_of HEAD)" == "$tree" ]] \
        || step_refuse "'$hook' passed but the tree changed while it ran; not recorded."
    # `steps` runs several of these at once: without the lock two records
    # race on gate-steps.tmp and one is lost, or both see "missing" and
    # neither writes the stamp. Held until this process exits.
    local lock_fd
    exec {lock_fd}>"$(steps_path).lock"
    flock "$lock_fd"
    record_step "$tree" "$hook"
    local missing id
    missing="$(missing_steps "$tree" "$ids")"
    if [[ -z "$missing" ]]; then
        echo "gate-stamp: every manual-stage hook passed on tree ${tree:0:12}; stamping"
        cmd_write
    else
        echo "gate-stamp: '$hook' recorded for tree ${tree:0:12}; still missing:"
        while IFS= read -r id; do echo "  $id"; done <<<"$missing"
    fi
}

# The input-keyed skip (.gate-inputs, gate-green): input_key, record_green.
# shellcheck source=gate_stamp_inputs.sh
source "$SCRIPT_DIR/gate_stamp_inputs.sh"

# Keep the other trees' records: worktrees share this file, and dropping them
# made two gates of one repo wipe each other's passes, so neither ever
# stamped (kartka, 2026-12-23). The newest KEEP_STEPS lines bound the file.
record_step() {
    local tree="$1" hook="$2" path kept
    path="$(steps_path)"
    kept="$(tail -n "$KEEP_STEPS" "$path" 2>/dev/null || true)"
    {
        [[ -n "$kept" ]] && printf '%s\n' "$kept"
        grep -Fxq -- "$tree $hook" <<<"$kept" || printf '%s %s\n' "$tree" "$hook"
    } > "$path.tmp"
    mv -f "$path.tmp" "$path"
}

missing_steps() {
    local tree="$1" ids="$2" path id
    path="$(steps_path)"
    while IFS= read -r id; do
        [[ -n "$id" ]] || continue
        grep -Fxqs -- "$tree $id" "$path" || printf '%s\n' "$id"
    done <<<"$ids"
}

# One `step` in a child process; never fails, so `wait -n` under set -e
# cannot end the run early. Result: "<exit code> <seconds>" in <id>.rc.
run_step_logged() {
    local hook="$1" logdir="$2" start=$SECONDS rc=0
    bash "$SELF" step "$hook" >"$logdir/$hook.log" 2>&1 || rc=$?
    printf '%s %s\n' "$rc" "$((SECONDS - start))" >"$logdir/$hook.rc"
}

cmd_steps() {
    local max_jobs=0
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -j | --jobs)
                [[ $# -ge 2 && "$2" =~ ^[1-9][0-9]*$ ]] || usage
                max_jobs="$2"
                shift 2
                ;;
            *) usage ;;
        esac
    done
    [[ -z "$(git status --porcelain --untracked-files=no)" ]] \
        || step_refuse "working tree differs from HEAD — commit first, then run steps."
    local tree ids missing first
    tree="$(tree_of HEAD)"
    ids="$(manual_ids)"
    missing="$(missing_steps "$tree" "$ids")"
    if [[ -z "$missing" ]]; then
        echo "gate-stamp: every manual-stage hook already passed on tree ${tree:0:12}"
        cmd_write
        return 0
    fi
    local -a todo rest=()
    mapfile -t todo <<<"$missing"
    first="$(head -n 1 <<<"$ids")"
    local logdir id
    # Per tree: another worktree's `steps` reads and writes the same ids.
    logdir="$(dirname "$(steps_path)")/gate-logs/${tree:0:12}"
    mkdir -p "$logdir"
    find "${logdir%/*}" -mindepth 1 -maxdepth 1 -mtime +7 -exec rm -rf {} +
    for id in "${todo[@]}"; do
        rm -f "$logdir/$id.rc"
        [[ "$id" == "$first" ]] || rest+=("$id")
    done
    local start=$SECONDS
    if [[ "${todo[0]}" == "$first" ]]; then
        echo "gate-stamp: $first (alone: the rest may share what it builds)"
        run_step_logged "$first" "$logdir"
        if [[ "$(cut -d' ' -f1 "$logdir/$first.rc")" != 0 ]]; then
            rest=()
        fi
    fi
    if ((${#rest[@]} > 0)); then
        ((max_jobs > 0)) || max_jobs=${#rest[@]}
        echo "gate-stamp: ${#rest[@]} step(s), $max_jobs at a time"
        for id in "${rest[@]}"; do
            while (($(jobs -rp | wc -l) >= max_jobs)); do
                wait -n || true
            done
            run_step_logged "$id" "$logdir" &
        done
        wait
    fi
    summarize_steps "$logdir" "$((SECONDS - start))" "${todo[@]}"
}

# Every id's result and time; each failure's log tail; exit 1 unless all passed.
summarize_steps() {
    local logdir="$1" total="$2" id rc secs failed=0
    shift 2
    for id in "$@"; do
        if [[ ! -f "$logdir/$id.rc" ]]; then
            printf '  %-6s %5s  %s\n' "SKIP" "-" "$id (the first step failed)"
            failed=1
            continue
        fi
        read -r rc secs <"$logdir/$id.rc"
        if [[ "$rc" == 0 ]]; then
            printf '  %-6s %4ss  %s\n' "ok" "$secs" "$id"
        else
            printf '  %-6s %4ss  %s\n' "FAIL" "$secs" "$id"
            failed=1
        fi
    done
    for id in "$@"; do
        [[ -f "$logdir/$id.rc" ]] || continue
        read -r rc _ <"$logdir/$id.rc"
        [[ "$rc" == 0 ]] && continue
        echo "---- $id (exit $rc): last lines of $logdir/$id.log"
        tail -n 20 "$logdir/$id.log"
    done
    if ((failed)); then
        echo "gate-stamp: steps FAILED after ${total}s; tree not stamped"
        return 1
    fi
    echo "gate-stamp: every step passed in ${total}s"
    cmd_check
}

main() {
    local cmd="${1:-}"
    [[ -n "$cmd" ]] || usage
    shift
    cd "$(git rev-parse --show-toplevel)"
    case "$cmd" in
        check) cmd_check "$@" ;;
        write) cmd_write "$@" ;;
        full)  cmd_full "$@" ;;
        step)  cmd_step "$@" ;;
        steps) cmd_steps "$@" ;;
        *) usage ;;
    esac
}

main "$@"

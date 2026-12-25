#!/bin/bash
# gate_stamp_run.sh -- `gate_stamp.sh steps`: the missing steps side by side, sourced by it
# (split out to keep gate_stamp.sh under the file-size cap). Not run alone.

# put_off LOG: true when the build queue ended this step before its turn came (exit 75).
# The queue keeps its place for the same command (120 s), so it is called again.
# A script around the build may turn the 75 into a 1: then the queue's line is the last one.
# No put-off: a step that waited, ran and failed, or that the time cap killed.
put_off() {
    ! grep -q '^TIME CAP:' "$1" || return 1
    ! grep -q '^- exit code: 75$' "$1" || return 0
    [[ "$(grep -v '^[[:space:]]*$' "$1" | tail -n 1)" == "buildlock: queued"* ]]
}

# One `step` in a child process; never fails, so `wait -n` under set -e
# cannot end the run early. Result: "<exit code> <seconds>" in <id>.rc.
# A step the build queue put off starts again, for GATE_QUEUE_SEC s at most.
run_step_logged() {
    local hook="$1" logdir="$2" start=$SECONDS waits=0 rc
    while :; do
        rc=0
        bash "$SELF" step "$hook" >"$logdir/$hook.log" 2>&1 || rc=$?
        ((rc != 0 && SECONDS - start < ${GATE_QUEUE_SEC:-1800})) || break
        put_off "$logdir/$hook.log" || break
        ((waits++)) || echo "gate-stamp: $hook waits for the build queue"
        sleep 1
    done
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

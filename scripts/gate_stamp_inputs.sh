#!/bin/bash
# gate_stamp_inputs.sh -- the input-keyed skip of gate_stamp.sh, sourced by it
# (split out to keep gate_stamp.sh under the file-size cap). Not run alone.

# ---- input-keyed skip ------------------------------------------------------
# A repo may list, per manual hook, the files that hook reads, in
# .gate-inputs at its root, one hook per line:
#     <hook-id>: <pathspec> [<pathspec>...]
# A pathspec is a git pathspec in this repo, or an absolute path (or ~/...)
# inside another git repo (e.g. an editable dependency). The hook's key hashes
# those files at HEAD (plus any uncommitted change in the other repos),
# .pre-commit-config.yaml and .gate-inputs itself. A key that passed once is
# not run again. A hook not listed has no key and always runs: the old rule.
# A spec `!<path>` drops a file (or directory) of this repo from the key, for a
# file every commit rewrites (diet-guard bumps app/pubspec.yaml's version on
# each commit, so a key holding it would never repeat).
inputs_path() { printf '%s/.gate-inputs\n' "$(git rev-parse --show-toplevel)"; }
green_path() { printf '%s/gate-green\n' "$(git rev-parse --git-common-dir)"; }

input_key() {
    local hook="$1" file line spec
    file="$(inputs_path)"
    [[ -f "$file" ]] || return 0
    line="$(grep -E -- "^${hook}:" "$file" | head -n 1 || true)"
    [[ -n "$line" ]] || return 0
    local -a here=(.pre-commit-config.yaml .gate-inputs) specs drop=()
    read -r -a specs <<<"${line#*:}"
    {
        for spec in "${specs[@]}"; do
            spec="${spec/#\~/$HOME}"
            if [[ "$spec" == '!'* ]]; then
                drop+=("${spec#!}")
            elif [[ "$spec" == /* ]]; then
                printf 'ext %s\n' "$spec"
                git -C "$spec" ls-tree -r HEAD -- . 2>&1
                git -C "$spec" diff HEAD -- . 2>&1
                git -C "$spec" ls-files --others --exclude-standard -- . 2>&1
            else
                here+=("$spec")
            fi
        done
        # ls-tree takes no :(exclude) pathspec, so drop by path here.
        git ls-tree -r HEAD -- "${here[@]}" | DROP="${drop[*]}" awk -F'\t' '
            BEGIN { n = split(ENVIRON["DROP"], d, " ") }
            { for (i = 1; i <= n; i++) {
                  p = d[i]; sub(/\/$/, "", p)
                  if ($2 == p || index($2, p "/") == 1) next } }
            { print }'
    } | sha256sum | cut -d' ' -f1
}

# One line per hook: a new key replaces the old one.
record_green() {
    local hook="$1" key="$2" path lock_fd
    path="$(green_path)"
    exec {lock_fd}>"$path.lock"
    flock "$lock_fd"
    { grep -sv -- "^$hook " "$path" || true; printf '%s %s\n' "$hook" "$key"; } >"$path.tmp"
    mv -f "$path.tmp" "$path"
    exec {lock_fd}>&-
}

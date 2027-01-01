#!/bin/bash
# Stands for every tool that needs the real root. It writes its call down,
# keeps the flags and mounts in files, and fails when FAIL matches the call.
# State: $WORLD/state/{calls,flags,mounts}.
tool="${0##*/}"
call="$tool $*"
state="$WORLD/state"
last="${*: -1}"

has() { [[ -f "$state/$1" ]] && grep -qxF -- "$2" "$state/$1"; }
drop() { # the last line that is $2
    local line
    line="$(grep -nxF -- "$2" "$state/$1" | tail -1 | cut -d: -f1)"
    [[ -z "$line" ]] || sed -i "${line}d" "$state/$1"
}

# A write to a file that is still locked is what the order of calls prevents.
if [[ "$tool" == cp ]]; then
    if has flags "$last"; then call+=" [LOCKED]"; fi
    if has mounts "$last"; then call+=" [MOUNTED]"; fi
fi
echo "$call" >>"$state/calls"

if [[ -n "$FAIL" && "$call" =~ $FAIL ]]; then
    echo "$tool: fails" >&2
    exit "${FAIL_CODE:-1}"
fi

case "$tool" in
    cp) exec /usr/bin/cp "$@" ;;
    chattr)
        if has mounts "$last"; then
            echo "chattr: read-only" >&2
            exit 1
        fi
        drop flags "$last" 2>/dev/null
        if [[ "$1" == +i ]]; then echo "$last" >>"$state/flags"; fi
        ;;
    lsattr) if has flags "$last"; then echo "----i--- $last"; else echo "-------- $last"; fi ;;
    mountpoint) has mounts "$last" ;;
    mount) if [[ "$1" == --bind ]]; then echo "$last" >>"$state/mounts"; fi ;;
    umount) drop mounts "$last" ;;
    systemctl)
        if [[ "$1" == is-active ]]; then
            echo "${ACTIVE-active}"
            [[ "${ACTIVE-active}" == active ]]
        fi
        ;;
    whoami) echo tester ;;
    sleep) ;;
    pacman) [[ "$1" != -Qi ]] ;;
    runuser)
        shift 3
        exec "$@"
        ;;
esac

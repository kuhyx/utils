#!/bin/bash
# Runs "$@" as a root that has an empty /etc and /usr/local of its own, and a
# /usr/bin/dart that hands out the program $EXE. Start it with `unshare -rm`.
set -euo pipefail
# By path: the fakes on PATH have a mount too, and that one mounts nothing.
/usr/bin/mount -t tmpfs none /etc
/usr/bin/mount -t tmpfs none /usr/local
if [[ -n "$(find /etc /usr/local -mindepth 1 -print -quit)" ]]; then
    echo "sandbox.sh: this is the real /etc, stop" >&2
    exit 9
fi
mkdir -p /etc/systemd/system /usr/local/bin
echo 'root:x:0:0::/nonexistent:/bin/bash' >/etc/passwd
# shellcheck disable=SC2016 # these are lines of another script
{
    echo '#!/bin/bash'
    echo '[[ "$1 $2" == "compile exe" && -f "$4" ]] || exit 9'
    echo "[[ -n '$EXE' ]] || { echo 'no dart today'; exit 1; }"
    echo "cp '$EXE' \"\$6\""
} >"$WORLD/dart"
chmod +x "$WORLD/dart"
/usr/bin/mount --bind "$WORLD/dart" /usr/bin/dart

# Two seconds are enough for the watcher of systemd.
cat >/usr/local/bin/sleep <<'EOF'
#!/bin/bash
[[ "$1" != 2 || -n "${NO_WATCHER:-}" ]] || guardctl file-guard enforce dummy-test
EOF
# pacman with its hooks.
cat >/usr/local/bin/pacman <<'EOF'
#!/bin/bash
echo "pacman $*"
for hook in /etc/pacman.d/hooks/*-block-*.hook; do
    [[ "$1" == -S && -e "$hook" ]] || continue
    grep -qxF "Target = ${*: -1}" "$hook" || continue
    $(sed -n 's/^Exec = //p' "$hook") || exit 1
done
EOF
chmod +x /usr/local/bin/*
export PATH="/usr/local/bin:$PATH"
"$@" || code=$?
# What is left behind.
echo "code ${code:-0}"
cd /
find etc usr/local -type f -printf '%M %p\n' | sort

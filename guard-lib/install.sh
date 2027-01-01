#!/bin/bash
# Installs guard-lib: guardctl to /usr/local/bin, its lib/ to
# /usr/local/lib/guard-lib, systemd unit templates, and the generic
# unlock-all/relock-all pacman hooks. Safe to re-run (idempotent copy).
# UTILS_GATE=python installs the shell guardctl alone: the way back.
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
    echo "install.sh must be run as root (it writes to /usr/local, /etc/systemd, /etc/pacman.d)" >&2
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

for tool in jq chattr lsattr systemctl; do
    command -v "$tool" >/dev/null 2>&1 || {
        echo "install.sh: required tool '$tool' not found on PATH" >&2
        exit 1
    }
done

# Compiles ../guard_lib_dart as the user who called sudo, in a folder of its
# own: root runs no program out of a cache that this user can write to.
compile_dart() {
    local build="$1" user="${SUDO_USER:-root}" home
    home="$(getent passwd "$user" | cut -d: -f6)"
    cp -R "$SCRIPT_DIR"/../guard_lib_dart/{bin,lib} "$build/"
    cat >"$build/packages.json" <<'EOF'
{"configVersion": 2, "packages": [
  {"name": "guard_lib", "rootUri": "./", "packageUri": "lib/", "languageVersion": "3.12"}]}
EOF
    chown -R "$user" "$build"
    local -a as_user=(runuser -u "$user" -- env -i "HOME=$home" PATH=/usr/bin:/bin)
    "${as_user[@]}" dart compile exe --packages="$build/packages.json" \
        "$build/bin/guardctl.dart" -o "$build/guardctl-dart" >"$build/log" 2>&1 &&
        "${as_user[@]}" "$build/guardctl-dart" --help >/dev/null 2>>"$build/log"
}

DART_TWIN=/usr/local/lib/guard-lib/guardctl-dart
BUILD="$(mktemp -d)"
trap 'rm -rf "$BUILD"' EXIT
HAVE_DART=0
if [[ "${UTILS_GATE:-dart}" != python ]]; then
    echo "Compiling the Dart guardctl ..."
    if compile_dart "$BUILD"; then
        HAVE_DART=1
    else
        echo "install.sh: no Dart guardctl, the shell one runs:" >&2
        tail -n 5 "$BUILD/log" >&2 || true
    fi
fi

echo "Installing guardctl to /usr/local/bin ..."
install -m 755 "$SCRIPT_DIR/guardctl" /usr/local/bin/guardctl

echo "Installing lib/ to /usr/local/lib/guard-lib ..."
install -d -m 755 /usr/local/lib/guard-lib
install -m 644 "$SCRIPT_DIR"/lib/*.sh /usr/local/lib/guard-lib/
if [[ "$HAVE_DART" -eq 1 ]]; then
    install -m 755 "$BUILD/guardctl-dart" "$DART_TWIN"
else
    # An old one must not run with the new shell files next to it.
    rm -f "$DART_TWIN"
fi

echo "Installing systemd unit templates ..."
install -m 644 "$SCRIPT_DIR"/systemd/guard-file@.path /etc/systemd/system/
install -m 644 "$SCRIPT_DIR"/systemd/guard-file@.service /etc/systemd/system/
install -m 644 "$SCRIPT_DIR"/systemd/guard-bind-mount@.service /etc/systemd/system/
systemctl daemon-reload

echo "Installing generic pacman unlock-all/relock-all hooks ..."
install -d -m 755 /etc/guard-lib/pacman-hooks
install -m 755 "$SCRIPT_DIR/pacman-hooks/guard-lib-unlock-all.sh" /etc/guard-lib/pacman-hooks/
install -m 755 "$SCRIPT_DIR/pacman-hooks/guard-lib-relock-all.sh" /etc/guard-lib/pacman-hooks/
install -d -m 755 /etc/pacman.d/hooks
install -m 644 "$SCRIPT_DIR/pacman-hooks/10-guard-lib-unlock-all.hook" /etc/pacman.d/hooks/
install -m 644 "$SCRIPT_DIR/pacman-hooks/90-guard-lib-relock-all.hook" /etc/pacman.d/hooks/

install -d -m 755 /etc/guard-lib/targets /etc/guard-lib/blocks /etc/guard-lib/canonical

echo "guard-lib installed. Try: guardctl file-guard install dummy-test --target /etc/guard-test-file"

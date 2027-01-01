#!/bin/bash

# ============================================================================
# Install free-llm, its two helpers, omniroute-gateway and the gateway timers
# for the current user.
#
# The names in ~/.local/bin link to launch.sh of this checkout (run it from the
# live ~/src/utils, never a worktree), which runs the compiled Dart programs.
# Their way back is the Python package, installed editable in its own venv at
# ~/.local/share/omniroute-offload/venv. Idempotent: rerun it after any change.
# ============================================================================

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
UTILS_DIR="$(dirname "$REPO_DIR")"
readonly REPO_DIR UTILS_DIR
readonly VENV_DIR="${HOME}/.local/share/omniroute-offload/venv"
readonly BIN_DIR="${HOME}/.local/bin"
readonly UNIT_DIR="${HOME}/.config/systemd/user"
readonly PROGRAMS=(free-llm free-llm-read-hook free-llm-check-dir omniroute-gateway)

fail() { printf 'install: FAILED -- %s\n' "$1" >&2; exit 1; }

build_venv() {
    [[ -x "$VENV_DIR/bin/python" ]] || /usr/bin/python3 -m venv "$VENV_DIR" || fail "venv"
    "$VENV_DIR/bin/pip" install --quiet --no-deps "$UTILS_DIR/kuhy_credit" || fail "kuhy_credit"
    "$VENV_DIR/bin/pip" install --quiet --no-deps -e "$REPO_DIR" || fail "omniroute-offload"
    "$VENV_DIR/bin/free-llm" --help >/dev/null || fail "the Python way back does not start"
}

# It was a package of the user before. That one has to go first: pip would
# write its scripts through the links, into this checkout.
drop_user_package() {
    /usr/bin/python3 -m pip uninstall --yes --quiet --break-system-packages omniroute-offload 2>/dev/null || true
}

link_programs() {
    local name
    mkdir -p "$BIN_DIR"
    for name in "${PROGRAMS[@]}"; do
        ln -sf "$REPO_DIR/launch.sh" "$BIN_DIR/$name"
        # Compiles it, so that no hook waits for that. The helpers have no
        # --help: one gets an empty call, one a folder that may go out.
        case "$name" in
            free-llm-read-hook) "$BIN_DIR/$name" </dev/null ;;
            free-llm-check-dir) "$BIN_DIR/$name" /var/log ;;
            *) "$BIN_DIR/$name" --help >/dev/null ;;
        esac || fail "$name does not start"
    done
}

install_timers() {
    mkdir -p "$UNIT_DIR"
    install -m644 "$REPO_DIR"/systemd/omniroute-* "$UNIT_DIR/"
    systemctl --user daemon-reload
    systemctl --user enable --now omniroute-health.timer omniroute-update.timer
    systemctl --user list-timers 'omniroute-*' --no-pager
}

main() {
    build_venv
    drop_user_package
    link_programs
    install_timers
}

main "$@"

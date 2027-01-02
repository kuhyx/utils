#!/bin/bash
# install.sh [--timer]: fetch the pinned scanners and rules of owasp.sh.
# Does nothing when they are there. --timer also installs the daily sweep.
# gate_cap/install.sh --all runs this every hour.
set -euo pipefail
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT

binary() { # URL SHA256 TARGET
    [[ -x "$3" ]] && return 0
    curl --proto '=https' -fsSL --retry 3 -o "$TMP/bin" "$1"
    echo "$2  $TMP/bin" | sha256sum --check --quiet || {
        echo "owasp: $1 is not the pinned file" >&2
        return 1
    }
    chmod 0755 "$TMP/bin"
    mv -f -- "$TMP/bin" "$3"
    echo "owasp: installed ${3##*/}"
}

rules() {
    [[ -d "$RULES" ]] && return 0
    git init -q "$TMP/src"
    git -C "$TMP/src" fetch -q --depth 1 "$RULES_URL" "$RULES_COMMIT" # the commit id is the checksum
    git -C "$TMP/src" checkout -q FETCH_HEAD
    mkdir "$TMP/rules"
    (cd "$TMP/src" && xargs -d '\n' cp --parents -t "$TMP/rules") <"$OWASP_HOME/rules.txt"
    mv -T -- "$TMP/rules" "$RULES" 2>/dev/null || [[ -d "$RULES" ]]
    echo "owasp: installed ${RULES##*/}"
}

timer() {
    local units="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
    mkdir -p "$units"
    install -m 0644 "$OWASP_HOME"/systemd/owasp-sweep.{service,timer} "$units/"
    systemctl --user daemon-reload
    systemctl --user enable --now owasp-sweep.timer
}

main() {
    local tool
    for tool in gitleaks jq curl git; do
        command -v "$tool" >/dev/null || { echo "owasp: please install $tool" >&2; exit 1; }
    done
    mkdir -p "$SHARE"
    binary "https://github.com/opengrep/opengrep/releases/download/v$OPENGREP_VERSION/opengrep_linux_x86" \
        "$OPENGREP_SHA256" "$OPENGREP"
    binary "https://github.com/google/osv-scanner/releases/download/v$OSV_VERSION/osv-scanner_linux_amd64" \
        "$OSV_SHA256" "$OSV"
    rules
    [[ "${1:-}" != --timer ]] || timer
}

main "$@"

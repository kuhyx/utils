#!/bin/bash

# ============================================================================
# Deploy the parts of utils that run on this machine, then prove they are live.
#
# utils is mostly libraries that apps pin by git tag, so "deploy" means:
#   1. every released library's tag for its current version is on origin
#      (sickdays, sync_settings_ui: the apps' pins resolve to the code on main);
#   2. the sickdays CLI + launcher run the checkout's code, via
#      sickdays/install.sh (its venv installs sickdays editable from here);
#   3. the app-errors ingest timer is active and runs this checkout's code,
#      via app_errors/install.sh.
#
# Run it from the live checkout (~/src/utils), never from a worktree: install.sh
# installs editable from its own directory, and a worktree path would point the
# live venv at a directory that gets deleted.
#
# Usage: scripts/deploy.sh [--verify-only]
# Exits non-zero unless every health check passes. Idempotent.
# ============================================================================

set -euo pipefail

# The Dart twin, scripts_dart, runs where it can. The code below is the way
# back: no dart, or UTILS_GATE=python.
UTILS_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export UTILS_HOME
rc=0
"$UTILS_HOME/scripts/dart_gate.sh" scripts_dart deploy "$@" || rc=$?
[[ $rc -eq 125 ]] || exit "$rc"

SCRIPT_NAME="$(basename "$0")"
UTILS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly SCRIPT_NAME UTILS_DIR
readonly VENV_DIR="${HOME}/.local/share/sickdays/venv"
readonly CLI_LINK="${HOME}/.local/bin/sickdays"
# Files no app gets from a pin: docs, lock files (pip, pub and npm resolve an
# app's own lock, never a dependency's), tests, example apps and generators. A release for these
# alone would make every pinning app update for nothing.
readonly NOT_SHIPPED=(
    ':(exclude,glob)**/*.md'
    ':(exclude,glob)**/uv.lock'
    ':(exclude,glob)**/pubspec.lock'
    ':(exclude,glob)**/pnpm-lock.yaml'
    ':(exclude,glob)**/tests/**'
    ':(exclude,glob)**/test/**'
    ':(exclude,glob)**/example/**'
    ':(exclude,glob)**/dart_test.yaml'
    ':(exclude,glob)kuhy_credit/generator/**'
    ':(exclude,glob)kuhy_credit_dart/tool/**'
    ':(exclude,glob)**/*.test.ts'
)

VERIFY_ONLY=0
FAILED=0

log() { printf 'deploy: %s\n' "$1" >&2; }
bad() { printf 'deploy: FAIL -- %s\n' "$1" >&2; FAILED=1; }

usage() {
    echo "Usage: $SCRIPT_NAME [--verify-only]"
    echo "  --verify-only  run the health checks without installing anything"
    exit 0
}

# Prints the version field of a pyproject.toml, pubspec.yaml or package.json.
manifest_version() {
    sed -nE 's/^(version( =|:)|  "version":) *"?([^",]+)"?,?$/\3/p' "$1" | head -n 1
}

# The newest version among a library's own manifest and those of its Flutter and
# web parts: a release that changes one part raises only that part's version.
newest_version() {
    local dir="$UTILS_DIR/$1" manifest="$2" part
    {
        manifest_version "$manifest"
        for part in "$dir/flutter/pubspec.yaml" "$dir/web/package.json"; do
            [[ ! -f "$part" ]] || manifest_version "$part"
        done
    } | sort -V | tail -n 1
}

# The tag <prefix>-v<version> for the version on disk must be on origin and
# hold this checkout's <dir>, NOT_SHIPPED files aside: code past its tag never
# reaches the apps that pin it.
check_tag() {
    local prefix="$1" dir="$2" manifest version tag changed
    manifest="$UTILS_DIR/$dir/pyproject.toml"
    [[ -f "$manifest" ]] || manifest="$UTILS_DIR/$dir/pubspec.yaml"
    [[ -f "$manifest" ]] || manifest="$UTILS_DIR/$dir/addons/dev_tools/dev_tools.cfg"
    [[ -f "$manifest" ]] || manifest="$UTILS_DIR/$dir/package.json"
    version="$(newest_version "$dir" "$manifest")"
    tag="${prefix}-v${version}"
    if ! git -C "$UTILS_DIR" fetch -q origin "+refs/tags/${tag}:refs/tags/${tag}" 2>/dev/null; then
        bad "${tag} is not on origin: tag and push it so the app pins resolve"
        return
    fi
    changed="$(git -C "$UTILS_DIR" diff --name-only --no-renames "$tag" HEAD -- "$dir" "${NOT_SHIPPED[@]}")"
    if [[ -n "$changed" ]]; then
        bad "${dir} changed after ${tag}: bump its version and release it (${changed//$'\n'/, })"
    else
        log "ok: ${tag} is on origin and holds the code of HEAD"
    fi
}

# The bare `sickdays` (what the launcher runs) must be the venv's CLI, and the
# venv must import the text-free sickdays from this checkout.
check_sickdays() {
    local target module
    target="$(readlink -f "$CLI_LINK" || true)"
    if [[ "$target" != "$(readlink -f "$VENV_DIR/bin/sickdays")" ]]; then
        bad "$CLI_LINK runs ${target:-nothing}, not the venv's sickdays"
    fi
    module="$("$VENV_DIR/bin/python" -I -c 'import sickdays; print(sickdays.__file__)' 2>/dev/null || true)"
    if [[ "$module" != "$UTILS_DIR/sickdays/"* ]]; then
        bad "the sickdays venv imports ${module:-nothing}, not $UTILS_DIR/sickdays"
    elif [[ -e "$(dirname "$module")/gui/_text.py" ]]; then
        bad "the live sickdays still has gui/_text.py (the pre-text-free GUI)"
    else
        log "ok: sickdays runs $module"
    fi
}

# The ingest timer must be active and its venv must import this checkout.
check_app_errors() {
    local module
    if ! systemctl --user is-active --quiet app-errors-ingest.timer; then
        bad "app-errors-ingest.timer is not active"
        return
    fi
    module="$("$HOME/.local/share/app-errors/venv/bin/python" -I -c 'import app_errors; print(app_errors.__file__)' 2>/dev/null || true)"
    if [[ "$module" != "$UTILS_DIR/app_errors/"* ]]; then
        bad "the app-errors venv imports ${module:-nothing}, not $UTILS_DIR/app_errors"
    else
        log "ok: app-errors ingest runs $module"
    fi
}

verify() {
    check_tag sickdays sickdays
    check_tag sync_settings_ui sync_settings_ui
    check_tag game-recording game_recording
    check_tag godot-dev-tools godot_dev_tools
    check_tag app-errors app_errors
    check_tag kuhy-credit kuhy_credit
    check_tag platform_location platform_location
    check_tag app_recorder app_recorder
    check_tag calendar_handoff calendar_handoff
    check_tag trip_map trip_map
    check_tag rtdb-relay rtdb_relay
    check_tag relay_http_flutter relay_http_flutter
    check_tag fuzzy_search fuzzy_search
    check_tag ts_core ts_core
    check_tag phone_claude phone_claude
    check_tag holds_dart holds_dart
    check_tag python_compat_dart python_compat_dart
    check_tag earned_time_dart earned_time_dart
    check_tag kuhy_credit_dart kuhy_credit_dart
    check_tag freedays_dart freedays_dart
    check_tag sickdays_dart sickdays_dart
    check_tag sickdays_picker sickdays_picker
    check_tag rtdb_relay_dart rtdb_relay_dart
    check_tag gatelock_dart gatelock_dart
    check_tag gatelock_window gatelock_window
    check_tag tray_icon_dart tray_icon_dart
    check_sickdays
    check_app_errors
    if [[ "$FAILED" -ne 0 ]]; then
        log "health check FAILED"
        exit 1
    fi
    log "healthy"
}

main() {
    if [[ "$VERIFY_ONLY" -eq 0 ]]; then
        log "installing sickdays from $UTILS_DIR/sickdays"
        "$UTILS_DIR/sickdays/install.sh"
        log "installing the app-errors ingest from $UTILS_DIR/app_errors"
        "$UTILS_DIR/app_errors/install.sh"
    fi
    verify
}

while [[ $# -gt 0 ]]; do
    case $1 in
        --verify-only) VERIFY_ONLY=1; shift ;;
        -h|--help) usage ;;
        *) echo "Unknown option: $1" >&2; exit 1 ;;
    esac
done

main

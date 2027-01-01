#!/bin/bash
# ============================================================================
# One-shot devstats run: installs git when missing (pacman), runs the compiled
# devstats_dart over ~/src (or the given --root), prints the tables, writes
# ~/data/devstats/report.html and opens it unless --no-open.
# Without dart, or with UTILS_GATE=python, it runs `python -m devstats`.
# Works from any cwd: the repo root is found from this script's own path.
# Usage: run.sh [--no-open] [compare flags...]   (run.sh --help lists them)
# Exit: devstats' own code (2 = no repos), 3 = setup failed.
# ============================================================================

set -euo pipefail

SELF="$(realpath "${BASH_SOURCE[0]}")"
readonly SELF
REPO_ROOT="$(dirname "$(dirname "$SELF")")"
readonly REPO_ROOT
readonly REPORT="$HOME/data/devstats/report.html"
readonly CAPPED="$HOME/.claude/scripts/capped.sh"
readonly EXIT_SETUP=3
readonly GATE=("$REPO_ROOT/scripts/dart_gate.sh" devstats_dart devstats)

die() {
    echo "devstats: $*" >&2
    exit "$EXIT_SETUP"
}

# Each argument is command:package. Installs every missing one first, then
# checks again, so one run installs them all.
ensure_tools() {
    local pair tool pkg
    for pair in "$@"; do
        tool="${pair%%:*}" pkg="${pair#*:}"
        if ! command -v "$tool" >/dev/null; then
            sudo pacman -S --needed "$pkg" || die "pacman could not install $pkg"
        fi
    done
    for pair in "$@"; do
        tool="${pair%%:*}"
        command -v "$tool" >/dev/null || die "$tool still missing after install"
    done
}

# Compiles the Dart program when its source is new: without the cap, which would
# make that take minutes.
has_dart() {
    "${GATE[@]}" --help >/dev/null
}

# The Python way needs datetime.UTC (3.11+); nothing from PyPI.
check_python() {
    local ver major minor
    ver="$(python3 -c 'import sys; print("%d.%d" % sys.version_info[:2])')"
    major="${ver%%.*}" minor="${ver#*.}"
    if ((major < 3 || (major == 3 && minor < 11))); then
        die "python3 >= 3.11 required, found $ver"
    fi
}

# Capped (2 GiB, 10 % CPU, idle IO) when kuhy's capped.sh exists, plain otherwise.
run_devstats() {
    local cmd=(env)
    if ((dart)); then
        cmd+=("DEVSTATS_DOC=$REPO_ROOT/devstats/DOCS-comparison.md" "${GATE[@]}")
    else
        cmd+=(UTILS_GATE=python "PYTHONPATH=$REPO_ROOT${PYTHONPATH:+:$PYTHONPATH}" python3 -P -m devstats)
    fi
    cmd+=(compare "$@")
    if [[ -x "$CAPPED" ]]; then
        "$CAPPED" "${cmd[@]}"
    else
        "${cmd[@]}"
    fi
}

usage() {
    echo "usage: run.sh [--no-open] [compare flags...]"
    echo "  --no-open  write $REPORT but do not open it"
    echo
    run_devstats --help
}

main() {
    local open=1 help=0 dart=0 args=() arg rc=0
    for arg in "$@"; do
        case "$arg" in
            --no-open) open=0 ;;
            -h | --help) help=1 ;;
            *) args+=("$arg") ;;
        esac
    done
    if has_dart; then
        dart=1
        ensure_tools git:git
    else
        ensure_tools python3:python git:git
        check_python
    fi
    if ((help)); then
        usage
        return 0
    fi
    if ((open)) && ! command -v xdg-open >/dev/null; then
        die "xdg-open missing: install xdg-utils or pass --no-open"
    fi
    run_devstats "${args[@]}" --html "$REPORT" || rc=$?
    if ((rc == 0 && open)); then
        setsid -f xdg-open "$REPORT" >/dev/null 2>&1
    fi
    return "$rc"
}

main "$@"; exit $?

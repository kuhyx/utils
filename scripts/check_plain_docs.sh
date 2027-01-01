#!/bin/bash

# ============================================================================
# Fail if a commit adds prose that breaks the plain rules.
#
# This is the REAL gate. Per-repo scripts/check_plain_docs.sh files are thin
# shims that exec this one (template: repo_contract/templates/
# check_plain_docs.shim.sh) -- do not overwrite this file with a shim.
#
# Only the lines the commit adds count, so old prose nobody touched does not
# block a commit; new prose in a human doc always has to pass. The checker
# (plain_docs/, `plain-docs --staged`) picks the human docs itself: CLAUDE.md,
# skills, prompts and vendored files are skipped.
#
# CI skips it: the spaCy models are ~600 MB, and "staged lines" mean nothing
# on a runner. Locally pre-commit and the Claude Code hook enforce it.
#
# Usage:
#   scripts/check_plain_docs.sh <file> [<file> ...]   # pre-commit passes these
# ============================================================================

set -euo pipefail

UTILS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly UTILS_ROOT
# Both versions need it: the Dart one has its parser there.
readonly INSTALLED="$UTILS_ROOT/plain_docs/.venv/bin/plain-docs"

main() {
    if [[ -n "${CI:-}" ]]; then
        echo "plain-docs: skipped in CI (local pre-commit and the Claude hook enforce it)"
        exit 0
    fi
    if [[ $# -eq 0 ]]; then
        exit 0
    fi
    if [[ ! -x "$INSTALLED" ]]; then
        echo "Error: plain-docs is not installed at $INSTALLED" >&2
        echo "       Run $UTILS_ROOT/plain_docs/install.sh" >&2
        exit 1
    fi

    exec "$UTILS_ROOT/scripts/plain_docs.sh" --staged "$@"
}

main "$@"

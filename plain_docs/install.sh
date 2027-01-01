#!/bin/bash
# Install plain-docs into its own .venv with the two spaCy models it needs,
# then link the CLI into ~/.local/bin. Idempotent.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly REPO_DIR
readonly VENV="${REPO_DIR}/.venv"
readonly BIN_DIR="${HOME}/.local/bin"

[[ -x "${VENV}/bin/python" ]] || python3 -m venv "${VENV}"
"${VENV}/bin/python" -m pip install -q --upgrade pip
"${VENV}/bin/python" -m pip install -q -e "${REPO_DIR}[dev,models]"
# A lean copy, so that a commit on a small laptop fits in its 10 s.
"${VENV}/bin/python" -m plain_docs.model

mkdir -p "${BIN_DIR}"
ln -sf "$(dirname "${REPO_DIR}")/scripts/plain_docs.sh" "${BIN_DIR}/plain-docs"
"${BIN_DIR}/plain-docs" --help >/dev/null
echo "plain-docs installed: ${BIN_DIR}/plain-docs"

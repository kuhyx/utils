"""Settle each edit of a file that is no doc, before Python loads anything big.

Claude Code runs this after every Write and Edit, by path, with ``python3 -S -s`` and ``"asyncRewake": true``: the
session goes on at once. Only a doc goes on to ``scripts/plain_docs_hook.sh --rewake``, which can take seconds
(spaCy); when lines break a rule it exits 2 and Claude Code wakes the session with the report.
"""

import json
import os
import sys

DOC_SUFFIXES = (".md", ".markdown", ".mdx", ".rst")  # scope.DOC_SUFFIXES; a test keeps them the same
UTILS_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.realpath(__file__))))
FULL_CHECK = os.path.join(UTILS_ROOT, "scripts", "plain_docs_hook.sh")


def maybe_doc(raw: bytes) -> bool:
    """Tell whether the edited file has the name of a doc."""
    try:
        path = json.loads(raw)["tool_input"]["file_path"]
    except (ValueError, KeyError, TypeError):
        return False
    return isinstance(path, str) and path.lower().endswith(DOC_SUFFIXES)


def main() -> int:
    """Leave, or become the full check with the same input."""
    raw = sys.stdin.buffer.read()
    if not maybe_doc(raw):
        return 0
    again = os.memfd_create("event")
    os.write(again, raw)
    os.lseek(again, 0, os.SEEK_SET)
    os.dup2(again, 0)
    os.execv(FULL_CHECK, [FULL_CHECK, "--rewake"])


if __name__ == "__main__":
    sys.exit(main())

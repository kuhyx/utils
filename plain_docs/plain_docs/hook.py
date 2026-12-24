"""Claude Code PostToolUse hook: each doc Claude writes for a human must pass.

Register ``hook_gate.py`` for Write, Edit and MultiEdit with ``asyncRewake``; it
starts this for docs only, with ``--rewake`` (report on stderr, exit 2). On its
own, ``plain-docs-hook`` reads the hook JSON on stdin and blocks with JSON.
It checks the lines of the file that changed since HEAD, so a small edit to
an old doc does not drag in the whole file. When a line breaks
a rule, the hook blocks with the report, and Claude must fix the lines.

Files outside git are skipped (scratch notes in /tmp), and so are files that
no human reads (see ``scope.is_human_doc``).
"""

from __future__ import annotations

import json
from pathlib import Path
import sys
from typing import cast

from plain_docs import cli, scope

TOOLS = frozenset({"Write", "Edit", "MultiEdit"})
MAX_LINES = 30


def report(path: Path) -> str | None:
    """Return the block message for a file, or None when it passes."""
    _, fails = cli.failures(path, mode="changed")
    if not fails:
        return None
    lines = [f.line() for f in fails[:MAX_LINES]]
    if len(fails) > MAX_LINES:
        lines.append(f"... and {len(fails) - MAX_LINES} more; run: plain-docs --changed {path}")
    return (
        f"plain-docs: {len(fails)} line(s) you wrote in {path} break the plain rules.\n"
        "A human reads this file, so fix each line before you go on:\n"
        "- English: one-syllable words from the top 10k list; Polish: 3 syllables at most.\n"
        "- Glossary terms pass at any length (plain_docs/data/glossary_*.yaml, repo .plain-docs.yaml).\n"
        "- Each line has 14 words or less, uses the active voice, and has a subject, a verb, and an object.\n"
        "- Do not cut facts to pass: split the line, or pick short words that keep the sense.\n\n"
        + "\n".join(lines)
        + f"\n\nCheck again with: plain-docs --changed {path}"
    )


def main() -> int:
    """Read the hook JSON and block on a failing human doc."""
    try:
        data = cast("dict[str, object]", json.load(sys.stdin))
    except json.JSONDecodeError:
        return 0
    if data.get("tool_name") not in TOOLS:
        return 0
    tool_input = cast("dict[str, object]", data.get("tool_input") or {})
    raw = tool_input.get("file_path")
    if not isinstance(raw, str):
        return 0
    path = Path(raw)
    if not path.is_file() or not scope.is_human_doc(path) or not scope.in_git(path):
        return 0
    message = report(path)
    if message and "--rewake" in sys.argv[1:]:
        print(message, file=sys.stderr)
        return 2
    if message:
        print(json.dumps({"decision": "block", "reason": message}))
    return 0


if __name__ == "__main__":
    sys.exit(main())

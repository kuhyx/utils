"""Tell Claude at once when an edit writes a text of more than one word (rule: one_word.py).

Claude Code runs this after each Write and Edit in every repo, old or new, with `"asyncRewake": true`: the session goes
on, and only a finding (exit 2) wakes it. It names just the texts on the lines that this edit wrote, so an app that still
has old long texts stays quiet about those. A clean edit costs no token.
"""

from __future__ import annotations

import json
import subprocess
import sys
from pathlib import Path

if __package__ in (None, ""):  # pragma: no cover - plain-script import path
    sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

# The files the rule reads. Here, because this file settles most edits before it loads the scanner.
SUFFIXES = (".dart", ".kt", ".java", ".py", ".gd", ".lua", ".luau", ".ts", ".js", ".mjs", ".tsx", ".jsx", ".vue", ".svelte",
            ".astro", ".html", ".xml", ".arb", ".json", ".tscn", ".sh")
FIX = (
    "kuhy's rule: each thing on a screen has at most one word. Cut these now: an icon and one word, or a tooltip with a"
    " drawing of what the click does. How: ~/src/utils/repo_contract/README.md, \"Apps use one word\". A text he comes to"
    " read goes into [one_word] `content` with a `reason`; a text that no screen shows may stay."
)


def written(event: dict, src: str) -> set[int]:
    """The line numbers this edit wrote."""
    result = event.get("tool_response")
    hunks = result.get("structuredPatch") if isinstance(result, dict) else None
    if not hunks:  # a new file
        return set(range(1, src.count("\n") + 2))
    lines = set()
    for hunk in hunks:
        at = hunk["newStart"]
        for line in hunk["lines"]:
            if line.startswith("+"):
                lines.add(at)
            at += not line.startswith(("-", "\\"))
    return lines


def own_repo(path: Path) -> Path | None:
    """The top of kuhy's repo that holds `path`; None for no repo and for another person's."""
    top = next((p for p in path.parents if (p / ".git").exists()), None)
    if top is None:
        return None
    done = subprocess.run(["git", "-C", str(top), "remote", "get-url", "origin"], capture_output=True, text=True, check=False)
    url = done.stdout.strip()
    return top if not url or "kuhyx/" in url else None


def report(event: dict) -> list[str]:
    """One line per text over one word that this edit wrote."""
    given = event.get("tool_input")
    path = Path(str(given.get("file_path", ""))) if isinstance(given, dict) else Path()
    if not path.name.endswith(SUFFIXES) or not path.is_file() or (repo := own_repo(path.resolve())) is None:
        return []
    from repo_contract import one_word  # noqa: PLC0415 - most edits end above, before the scanner loads

    name = path.resolve().relative_to(repo).as_posix()
    table = one_word.settings(repo)
    if not one_word.judged(name, table) or not one_word.is_app(repo):
        return []
    src = one_word.read_text(path)
    new = written(event, src)
    own = one_word.names(repo, table, one_word.files(repo))
    return [one_word.say(name, hit) for hit in one_word.judge(name, src, own) if hit.line in new]


def main() -> int:
    """0 when the edit is clean; 2 with the findings on stderr."""
    try:
        event = json.loads(sys.stdin.buffer.read())
    except ValueError:
        return 0
    found = report(event) if isinstance(event, dict) else []
    if not found:
        return 0
    more = [f"and {len(found) - 12} more"] if len(found) > 12 else []
    print("\n".join(["More than one word:", *found[:12], *more, FIX]), file=sys.stderr)
    return 2


if __name__ == "__main__":  # pragma: no cover
    sys.exit(main())

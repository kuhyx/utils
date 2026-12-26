"""An app hands its events to kuhy's own calendar app and to no other (kuhy, 2026-12-26).

"ALL my existing AND future apps should use MY own calendar app to add events."
The way there is the Flutter package `calendar_handoff` in this repo. Tests and
docs may name another calendar. A repo with a reason writes
`[calendar] skip = "<reason>"` in the `repo-contract.toml` at its root.
"""

from __future__ import annotations

import re
import subprocess
from pathlib import Path

from repo_contract.launcher import table_skip
from repo_contract.sources import read_text

_OWN = "google-calendar-client"
_CODE = ("*.dart", "*.kt", "*.java", "*.ts", "*.tsx", "*.js", "*.mjs", "*.svelte", "*.astro", "*pubspec.yaml")
_TESTS = re.compile(r"tests?|e2e|fixtures|node_modules|vendor|build|dist")
_OTHERS = re.compile(
    r"""calendar\.google\.com(?:['"]\s*,\s*['"])?/calendar/(?:u/\d+/)?(?:render|r/eventedit)"""
    r"|\bCalendarContract\b|\bcom\.google\.android\.calendar\b|\badd_2_calendar\b|\bdevice_calendar\b"
)


def _git(repo: Path, *words: str) -> str:
    return subprocess.run(["git", "-C", str(repo), *words], capture_output=True, text=True, check=True).stdout


def problems(repo: Path) -> list[str]:
    """One problem per source file that sends events to another calendar."""
    common = Path(_git(repo, "rev-parse", "--path-format=absolute", "--git-common-dir").strip())
    if common.parent.name == _OWN or table_skip(repo, "calendar") is not None:
        return []
    found = []
    for name in _git(repo, "ls-files", "-z", "--", *_CODE).split("\0"):
        if not name or any(_TESTS.fullmatch(part) for part in Path(name).parts[:-1]):
            continue
        if other := _OTHERS.search(read_text(repo / name)):
            found.append(
                f"{name}: {other[0]} is another calendar; events go to kuhy's own app"
                " through calendar_handoff (utils/calendar_handoff/README.md)"
            )
    return found

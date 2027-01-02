"""Every new Godot game mounts the shared F12 feedback addon (kuhy, 2027-01-02).

"make a separate repo just for this package and use it in ALL future godot projects."
The package is the repo `godot-feedback`; its `mount.sh` links the addon and its
README has the lines that load it. Repos older than the rule may go without. A repo
with a reason writes `[godot_feedback] skip = "<reason>"` in its `repo-contract.toml`.
"""

from __future__ import annotations

import re
import subprocess
from pathlib import Path

from repo_contract.calendar_app import _git
from repo_contract.launcher import table_skip
from repo_contract.sources import read_text

_OWN = "godot-feedback"
_SINCE = "2027-01-02"
_NOT_THE_GAME = re.compile(r"tests?|fixtures|vendor|build|addons")
_LOADS = "addons/dev_tools/dev_tools.gd"


def _first_commit(repo: Path) -> str | None:
    """The day of the oldest first commit; None before any commit."""
    words = ["git", "-C", str(repo), "log", "--max-parents=0", "--format=%as", "HEAD"]
    git = subprocess.run(words, capture_output=True, text=True, check=False)
    return min(git.stdout.split(), default=None) if git.returncode == 0 else None


def problems(repo: Path) -> list[str]:
    """One problem per Godot project in a new repo that has no F12 feedback."""
    names = [name for name in _git(repo, "ls-files", "-z").split("\0") if name]
    games = [
        name
        for name in names
        if Path(name).name == "project.godot" and not any(_NOT_THE_GAME.fullmatch(p) for p in Path(name).parts[:-1])
    ]
    if not games or table_skip(repo, "godot_feedback") is not None:
        return []
    common = Path(_git(repo, "rev-parse", "--path-format=absolute", "--git-common-dir").strip())
    first = _first_commit(repo)
    if common.parent.name == _OWN or (first is not None and first < _SINCE):
        return []
    found = []
    for game in games:
        folder = game.removesuffix("project.godot")
        scripts = [name for name in names if name.startswith(folder) and name.endswith(".gd")]
        if not any(_LOADS in read_text(repo / name) for name in scripts):
            found.append(
                f"{game}: no F12 feedback; run ~/src/godot-feedback/mount.sh on its folder"
                f" and load {_LOADS} (godot-feedback/README.md)"
            )
    return found

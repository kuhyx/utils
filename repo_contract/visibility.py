"""Is a repo public on GitHub? The browser-version rule binds public repos only.

On a CI runner the event payload says so, with no network call. On a PC nothing
in the checkout does, so the pre-commit gate does not guess: it checks a table
that is there and leaves a missing one to CI. `sweep.py` asks GitHub once.
"""

from __future__ import annotations

import json
import os
import subprocess
from pathlib import Path


def ci_says_public(repo: Path) -> bool:
    """True when this is a CI run for `repo` itself and GitHub calls it public."""
    event = os.environ.get("GITHUB_EVENT_PATH")
    workspace = os.environ.get("GITHUB_WORKSPACE")
    if not event or not workspace or Path(workspace).resolve() != repo.resolve():
        return False
    try:
        payload = json.loads(Path(event).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return False
    return payload.get("repository", {}).get("private") is False


def origin_name(repo: Path) -> str:
    """The repo's name in its origin URL; empty without an origin."""
    result = subprocess.run(
        ["git", "-C", str(repo), "remote", "get-url", "origin"],
        capture_output=True,
        text=True,
        check=False,
    )
    url = result.stdout.strip().rstrip("/").removesuffix(".git")
    return url.replace(":", "/").rsplit("/", 1)[-1]


def public_names() -> frozenset[str]:
    """Names of kuhy's public, unarchived repos; empty when `gh` cannot answer."""
    command = ["gh", "repo", "list", "--visibility", "public", "--no-archived"]
    try:
        result = subprocess.run(
            [*command, "--limit", "500", "--json", "name"],
            capture_output=True,
            text=True,
            check=True,
            timeout=60,
        )
        return frozenset(row["name"] for row in json.loads(result.stdout))
    except (OSError, ValueError, subprocess.SubprocessError):
        return frozenset()

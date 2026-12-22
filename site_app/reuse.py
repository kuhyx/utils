"""Do not build twice: `--check`, commit, publish is one build, not two.

The key is the content of the working tree (a git tree id, so a commit of the
same content keeps it), the build command and the app name. A build is reused
only when its output is still the one this module recorded. What git ignores or
what lies outside the repo is not in the key: `publish.py --fresh` builds anyway.
"""

from __future__ import annotations

import hashlib
import json
import os
import shutil
import subprocess
import tempfile
from pathlib import Path

from repo_contract.site_app import SiteApp

STAMPS = Path.home() / ".cache/site-apps/.builds"


def _git(repo: Path, *args: str, env: dict[str, str] | None = None) -> str:
    """One git command's output."""
    done = subprocess.run(
        ["git", "-C", str(repo), *args],
        capture_output=True,
        text=True,
        check=True,
        env=env,
    )
    return done.stdout.strip()


def key(repo: Path, app: SiteApp) -> str:
    """What the build depends on; empty when git cannot say."""
    try:
        index = Path(
            _git(repo, "rev-parse", "--path-format=absolute", "--git-path", "index")
        )
        objects = _git(
            repo, "rev-parse", "--path-format=absolute", "--git-path", "objects"
        )
        with tempfile.TemporaryDirectory(prefix="site-key-") as tmp:
            # A throwaway index and object store: the repo's own stay as they are.
            env = {
                **os.environ,
                "GIT_INDEX_FILE": f"{tmp}/index",
                "GIT_OBJECT_DIRECTORY": tmp,
                "GIT_ALTERNATE_OBJECT_DIRECTORIES": objects,
            }
            if index.is_file():
                shutil.copyfile(index, f"{tmp}/index")
            _git(repo, "add", "-A", env=env)
            tree = _git(repo, "write-tree", env=env)
    except (OSError, subprocess.CalledProcessError):
        return ""
    return hashlib.sha256(
        "\0".join([tree, app.name, app.build, app.dist]).encode()
    ).hexdigest()


def _listing(dist: Path) -> str:
    """A cheap fingerprint of the output: names, sizes, times."""
    rows = [
        (str(p.relative_to(dist)), s.st_size, s.st_mtime_ns)
        for p in dist.rglob("*")
        if (s := p.lstat())
    ]
    return hashlib.sha256(json.dumps(sorted(rows)).encode()).hexdigest()


def _stamp(repo: Path, app: SiteApp) -> Path:
    return (
        STAMPS
        / f"{app.name}-{hashlib.sha256(str(repo).encode()).hexdigest()[:12]}.json"
    )


def fresh(repo: Path, app: SiteApp, now: str) -> bool:
    """True when `dist` still holds the build of exactly these inputs."""
    try:
        seen = json.loads(_stamp(repo, app).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return False
    return bool(now) and seen == {"key": now, "dist": _listing(repo / app.dist)}


def record(repo: Path, app: SiteApp, now: str) -> None:
    """Remember that `dist` is the build of these inputs."""
    if now:
        STAMPS.mkdir(parents=True, exist_ok=True)
        text = json.dumps({"key": now, "dist": _listing(repo / app.dist)})
        _stamp(repo, app).write_text(text, encoding="utf-8")

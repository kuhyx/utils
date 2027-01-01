"""Do not build twice: `--check`, commit, publish is one build, not two.

The key is the content of the working tree (a git tree id, so a commit of the
same content keeps it), the build command and the app name. A build is reused
only when its output is still the one this module recorded. What git ignores or
what lies outside the repo is not in the key: `publish.py --fresh` builds anyway.

A Flutter compile takes minutes, so there the key leaves out what a web build
never reads: the tests and the other platforms' folders of each package, the
docs next to a pubspec, and the `version:` line, which the commit hooks bump
(a reused build then names the version before it).

The browser check is kept the same way: the same output, checked by the same
code, has the same verdict.
"""

from __future__ import annotations

import hashlib
import json
import os
import re
import shutil
import subprocess
import tempfile
from pathlib import Path, PurePosixPath
from typing import Any

from repo_contract.site_app import SiteApp

STAMPS = Path.home() / ".cache/site-apps/.builds"
NOT_WEB = ("test", "integration_test", "android", "ios", "linux", "macos", "windows")
VERSION = re.compile(r"^version:.*$", re.MULTILINE)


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


def _unread(path: PurePosixPath, packages: dict[PurePosixPath, str]) -> bool:
    """True for a file that `flutter build web` does not read."""
    for home, pubspec in packages.items():
        if not path.is_relative_to(home):
            continue
        inner = path.relative_to(home).parts
        if len(inner) > 1 and inner[0] in NOT_WEB:
            return True
        if len(inner) == 1 and path.suffix == ".md" and path.name not in pubspec:
            return True
    return False


def _flutter_inputs(repo: Path, env: dict[str, str]) -> str:
    """The files a Flutter web build can depend on, as text; empty when this is no Flutter repo."""
    files: dict[PurePosixPath, str] = {}
    for row in _git(repo, "ls-files", "-s", "-z", env=env).split("\0"):
        if row:
            what, _, name = row.partition("\t")
            files[PurePosixPath(name)] = what
    packages = {
        path.parent: VERSION.sub("", (repo / path).read_text(encoding="utf-8"))
        for path in files
        if path.name == "pubspec.yaml"
    }
    rows = [
        f"{path} {packages[path.parent] if path.name == 'pubspec.yaml' else what}"
        for path, what in sorted(files.items())
        if not _unread(path, packages)
    ]
    return "\n".join(rows) if packages else ""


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
                # With its time: by that git knows which files it must read again.
                shutil.copy2(index, f"{tmp}/index")
            _git(repo, "add", "-A", env=env)
            tree = _flutter_inputs(repo, env) or _git(repo, "write-tree", env=env)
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


def proof(dist: Path, tools: list[Path]) -> str:
    """What a browser verdict depends on: the output and the code that stages and checks it."""
    code = [hashlib.sha256(tool.read_bytes()).hexdigest() for tool in tools]
    return hashlib.sha256("\0".join([_listing(dist), *code]).encode()).hexdigest()


def verdict(repo: Path, app: SiteApp, now: str, card: Path) -> dict[str, Any] | None:
    """The verdict of the check that passed with this proof, while its screenshot is there."""
    try:
        seen = json.loads(_stamp(repo, app).with_suffix(".pass").read_text("utf-8"))
        same = seen["proof"] == now and seen["card"] == _file(card)
    except (OSError, ValueError, KeyError):
        return None
    return seen["verdict"] if same else None


def record_pass(repo: Path, app: SiteApp, now: str, card: Path, found: dict[str, Any]) -> None:
    """Remember a browser check that passed."""
    STAMPS.mkdir(parents=True, exist_ok=True)
    text = json.dumps({"proof": now, "card": _file(card), "verdict": found})
    _stamp(repo, app).with_suffix(".pass").write_text(text, encoding="utf-8")


def _file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()

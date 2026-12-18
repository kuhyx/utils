"""Which files a human reads, and which of their lines just changed.

A human doc is a Markdown or reST file that is not written for an AI agent
(CLAUDE.md, AGENTS.md, skills, prompts) and does not sit in vendored or built
code. A repo can drop more files with ``exclude:`` globs in .plain-docs.yaml.

The checks look at changed lines only: what git sees as added since HEAD (or
in the index, for a commit). A file git does not track yet is new, so every
line counts. Old prose that nobody touched does not block anyone; new prose
always meets the rules.
"""

from __future__ import annotations

from fnmatch import fnmatch
import os
from pathlib import Path
import re
import subprocess

from plain_docs import glossary

DOC_SUFFIXES = frozenset({".md", ".markdown", ".mdx", ".rst"})

# Files an AI agent reads, not a human: the rules would only cost tokens there.
_AI_NAME = re.compile(
    r"^(CLAUDE.*|AGENTS|GEMINI|SKILL|copilot-instructions|DOCS-task)\.md$|\.(instructions|prompt|agent)\.md$",
)
_LICENSE = re.compile(r"^(LICEN[CS]E|COPYING)", re.IGNORECASE)
# Folders that hold agent text, vendored code, or build output.
_SKIP_DIRS = frozenset(
    {
        ".claude",
        "skills",
        "prompts",
        "third_party",
        "vendor",
        "node_modules",
        ".venv",
        "venv",
        ".git",
        "build",
        "dist",
        ".dart_tool",
        ".pytest_cache",
        "site-packages",
        "__pycache__",
    },
)
_GITHUB_AI_DIRS = frozenset({"prompts", "instructions", "agents"})
_HUNK = re.compile(r"^@@ -\d+(?:,\d+)? \+(\d+)(?:,(\d+))? @@", re.MULTILINE)


def is_human_doc(path: Path) -> bool:
    """Tell whether a human is the reader of this file."""
    if path.suffix.lower() not in DOC_SUFFIXES or _AI_NAME.search(path.name) or _LICENSE.match(path.name):
        return False
    parts = path.parts[:-1]
    if any(part in _SKIP_DIRS for part in parts):
        return False
    if any(a == ".github" and b in _GITHUB_AI_DIRS for a, b in zip(parts, parts[1:], strict=False)):
        return False
    config = glossary.load_config(glossary.find_config(path.resolve()))
    if config.root is not None and config.exclude:
        try:
            rel = path.resolve().relative_to(config.root).as_posix()
        except ValueError:
            return True
        return not any(fnmatch(rel, pattern) for pattern in config.exclude)
    return True


def find_docs(folder: Path) -> list[Path]:
    """List the human docs under a folder, skipping the folders above."""
    found: list[Path] = []
    for path in sorted(folder.rglob("*")):
        if path.is_file() and not any(p in _SKIP_DIRS for p in path.relative_to(folder).parts[:-1]):
            if is_human_doc(path):
                found.append(path)
    return found


# A hook runs at the repo root with GIT_DIR set (a worktree commit) and maybe
# GIT_WORK_TREE=.: git reads both from the current folder, and ``git -C`` would
# read them from the doc's folder instead. Pin them as full paths.
_GIT_PATH_VARS = ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE")


def _git_env() -> dict[str, str]:
    env = dict(os.environ)
    for name in _GIT_PATH_VARS:
        if env.get(name):
            env[name] = os.path.abspath(env[name])  # noqa: PTH100  (keeps the path as given)
    if env.get("GIT_DIR") and not env.get("GIT_WORK_TREE"):
        top = subprocess.run(
            ["git", "rev-parse", "--show-toplevel"],  # noqa: S607
            capture_output=True,
            text=True,
            check=False,
            env=env,
        ).stdout.strip()
        if top:
            env["GIT_WORK_TREE"] = top
    return env


def _git(path: Path, *args: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(  # noqa: S603  (fixed argv, no shell)
        ["git", "-C", str(path.parent), *args],  # noqa: S607
        capture_output=True,
        text=True,
        check=False,
        env=_git_env(),
    )


def in_git(path: Path) -> bool:
    """Tell whether the file sits in a git work tree."""
    return _git(path, "rev-parse", "--is-inside-work-tree").stdout.strip() == "true"


def added_lines(path: Path, *, staged: bool) -> set[int] | None:
    """Return the lines git sees as added, or None when each line counts.

    ``staged`` compares the index with HEAD (a commit); else the work tree
    with HEAD (an edit). None means a new file, a repo with no commit yet,
    or a file outside git.
    """
    if not in_git(path):
        return None
    if _git(path, "ls-files", "--error-unmatch", "--", path.name).returncode != 0:
        return None  # untracked: new to git, so each line is new
    if _git(path, "rev-parse", "--verify", "-q", "HEAD").returncode != 0:
        return None
    args = ["diff", "-U0", "--no-color", "--no-ext-diff"]
    args += ["--cached"] if staged else ["HEAD"]
    out = _git(path, *args, "--", path.name).stdout
    lines: set[int] = set()
    for match in _HUNK.finditer(out):
        start, count = int(match.group(1)), int(match.group(2) or "1")
        lines.update(range(start, start + count))
    return lines

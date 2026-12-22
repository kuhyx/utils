"""Throwaway repos with manual-stage hooks, for the gate_stamp.sh tests."""

from __future__ import annotations

import subprocess
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "gate_stamp.sh"

CONFIG = """\
default_stages: [pre-commit]
repos:
  - repo: local
    hooks:
      - id: ok-a
        name: ok a
        entry: "true"
        language: system
        pass_filenames: false
        always_run: true
        stages: [manual]
      - id: ok-b
        name: ok b
        entry: "true"
        language: system
        pass_filenames: false
        always_run: true
        stages: [pre-push, manual]
      - id: bad
        name: bad
        entry: "false"
        language: system
        pass_filenames: false
        always_run: true
        stages: [manual]
      - id: commit-only
        name: commit only
        entry: "true"
        language: system
        pass_filenames: false
        always_run: true
"""


def git(repo: Path, *args: str) -> str:
    return subprocess.run(
        ["git", *args], cwd=repo, check=True, capture_output=True, text=True
    ).stdout.strip()


def gate(repo: Path, *args: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["bash", str(SCRIPT), *args],
        cwd=repo,
        check=False,
        capture_output=True,
        text=True,
    )


def make_repo(path: Path, config: str) -> Path:
    path.mkdir()
    git(path, "init", "-q", "-b", "main")
    git(path, "config", "user.name", "t")
    git(path, "config", "user.email", "t@example.invalid")
    (path / ".pre-commit-config.yaml").write_text(config, encoding="utf-8")
    (path / "f.txt").write_text("x\n", encoding="utf-8")
    git(path, "add", ".")
    git(path, "commit", "-q", "-m", "init")
    return path


def git_dir(repo: Path) -> Path:
    return (repo / git(repo, "rev-parse", "--git-dir")).resolve()


def tree(repo: Path) -> str:
    return git(repo, "rev-parse", "HEAD^{tree}")


# N hooks that only sleep: side by side the run must finish far below
# N * sleep, and every one of the N concurrent records must survive (without
# the flock in `step`, two records racing on gate-steps.tmp lose one).
def slow_config(n: int, sleep: float = 0.6) -> str:
    hooks = "".join(
        f"""\
      - id: slow-{i}
        name: slow {i}
        entry: sleep {sleep}
        language: system
        pass_filenames: false
        always_run: true
        stages: [manual]
"""
        for i in range(n)
    )
    return f"default_stages: [pre-commit]\nrepos:\n  - repo: local\n    hooks:\n{hooks}"

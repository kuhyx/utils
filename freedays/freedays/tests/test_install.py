# Copyright (c) 2026 Krzysztof Rudnicki
"""install.sh puts every declared dependency into the venv.

The package itself goes in with --no-deps, so each sibling package that
pyproject names needs a pip line of its own. kuhy_credit had none: on a PC
with no freedays venv the installer built one, its own check ran
``freedays status``, and that died with ModuleNotFoundError (the Yoga,
2026-12-23). The main PC never showed it, because its venv got the package
by hand long ago.
"""

from __future__ import annotations

from pathlib import Path
import re
import tomllib

ROOT = Path(__file__).resolve().parents[2]


def _sibling_dirs() -> list[str]:
    """Return the utils subdirectory each declared dependency lives in."""
    project = tomllib.loads((ROOT / "pyproject.toml").read_text())["project"]
    dirs = []
    for dep in project["dependencies"]:
        match = re.search(r"subdirectory=([\w-]+)", dep)
        assert match, f"dependency without a utils subdirectory: {dep}"
        dirs.append(match.group(1))
    return dirs


def _pip_targets() -> set[str]:
    """Return the sibling directories install.sh hands to the venv's pip."""
    script = (ROOT / "install.sh").read_text()
    return set(
        re.findall(r'bin/pip" install [^\n]*"\$UTILS_DIR/([\w-]+)"', script),
    )


def test_install_installs_every_dependency() -> None:
    siblings = _sibling_dirs()
    assert siblings, "pyproject names no dependency: the check would be empty"
    targets = _pip_targets()
    for sub in siblings:
        assert sub in targets, f"install.sh has no pip line for {sub}"
        assert (ROOT.parent / sub).is_dir(), sub

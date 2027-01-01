"""deploy.sh: a tag is stale only when a file the apps get from it changed.

Each test builds a throwaway utils checkout (every pinned package, tagged and
pushed to a bare origin) with a fake HOME and systemctl, changes one file after
the tags, and runs the real deploy.sh --verify-only.
"""

from __future__ import annotations

import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

from gate_stamp_repo import git

SCRIPT = Path(__file__).resolve().parent.parent / "deploy.sh"
# Read from the script, so that a new package cannot be missing here.
PINS = dict(
    re.findall(r"^    check_tag (\S+) (\S+)$", SCRIPT.read_text("utf-8"), re.M)
)


def _write(path: Path, text: str, *, run: bool = False) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")
    if run:
        path.chmod(0o755)


@pytest.fixture
def utils(tmp_path: Path) -> Path:
    """A healthy checkout: every tag is on origin and equals HEAD."""
    root = tmp_path / "utils"
    root.mkdir()
    git(root, "init", "-q", "-b", "main")
    git(root, "config", "user.name", "t")
    git(root, "config", "user.email", "t@example.com")
    git(root, "config", "core.hooksPath", "/dev/null")
    (root / "scripts").mkdir()
    shutil.copy(SCRIPT, root / "scripts/deploy.sh")
    # The source of the compiled script is in the real checkout.
    _write(
        root / "scripts/dart_gate.sh",
        f'#!/bin/sh\nexec "{SCRIPT.parent}/dart_gate.sh" "$@"\n',
        run=True,
    )
    for name in PINS.values():
        _write(root / name / "pyproject.toml", '[project]\nversion = "0.1.0"\n')
        _write(root / name / "code.py", "X = 1\n")
    git(root, "add", "-A")
    git(root, "commit", "-q", "-m", "release")
    for prefix in PINS:
        git(root, "tag", f"{prefix}-v0.1.0")
    git(tmp_path, "init", "-q", "--bare", "origin.git")
    git(root, "remote", "add", "origin", str(tmp_path / "origin.git"))
    git(root, "push", "-q", "--tags", "origin", "main")

    share = tmp_path / "home/.local/share"
    for app, package in (("sickdays", "sickdays"), ("app-errors", "app_errors")):
        module = root / package / package / "__init__.py"
        _write(share / app / "venv/bin/python", f"#!/bin/sh\necho {module}\n", run=True)
    _write(share / "sickdays/venv/bin/sickdays", "#!/bin/sh\n", run=True)
    link = tmp_path / "home/.local/bin/sickdays"
    link.parent.mkdir(parents=True)
    link.symlink_to(share / "sickdays/venv/bin/sickdays")
    _write(tmp_path / "bin/systemctl", "#!/bin/sh\nexit 0\n", run=True)
    return root


def _change(utils: Path, name: str) -> None:
    _write(utils / name, "changed after the tag\n")
    git(utils, "add", "-A")
    git(utils, "commit", "-q", "-m", "later")


def _verify(utils: Path) -> subprocess.CompletedProcess[str]:
    env = {
        **os.environ,
        "HOME": str(utils.parent / "home"),
        # The compiled script is found here, not built again for each test.
        "XDG_CACHE_HOME": os.environ.get("XDG_CACHE_HOME")
        or str(Path.home() / ".cache"),
        "PATH": f"{utils.parent / 'bin'}:{os.environ['PATH']}",
    }
    return subprocess.run(
        ["bash", str(utils / "scripts/deploy.sh"), "--verify-only"],
        capture_output=True,
        text=True,
        check=False,
        env=env,
    )


def test_untouched_tags_are_healthy(utils: Path) -> None:
    proc = _verify(utils)
    assert proc.returncode == 0, proc.stderr
    assert "ok: kuhy-credit-v0.1.0" in proc.stderr


@pytest.mark.parametrize(
    "name",
    [
        "godot_dev_tools/README.md",
        "rtdb_relay/CLAUDE.md",
        "app_errors/uv.lock",
        "rtdb_relay/dart/pubspec.lock",
        "ts_core/pnpm-lock.yaml",
        "kuhy_credit/tests/conftest.py",
        "app_errors/app_errors/tests/test_x.py",
        "fuzzy_search/test/fuzzy_test.dart",
        "ts_core/src/clock.test.ts",
    ],
)
def test_a_file_no_app_gets_needs_no_release(utils: Path, name: str) -> None:
    _change(utils, name)
    proc = _verify(utils)
    assert proc.returncode == 0, proc.stderr


@pytest.mark.parametrize(
    "name",
    [
        "kuhy_credit/code.py",
        "kuhy_credit/pyproject.toml.in",
        "kuhy_credit/latest/code.py",
        "kuhy_credit/unlock.py",
    ],
)
def test_changed_code_still_needs_a_release(utils: Path, name: str) -> None:
    _change(utils, name)
    proc = _verify(utils)
    assert proc.returncode == 1
    assert "FAIL -- kuhy_credit changed after kuhy-credit-v0.1.0" in proc.stderr
    assert name in proc.stderr


def test_code_next_to_a_readme_change_still_fails(utils: Path) -> None:
    _change(utils, "ts_core/README.md")
    _change(utils, "ts_core/dist/clock.js")
    proc = _verify(utils)
    assert proc.returncode == 1
    assert "ts_core/dist/clock.js" in proc.stderr
    assert "README" not in proc.stderr


def test_deleted_code_needs_a_release(utils: Path) -> None:
    git(utils, "rm", "-q", "sickdays/code.py")
    git(utils, "commit", "-q", "-m", "drop")
    assert _verify(utils).returncode == 1


@pytest.mark.parametrize(
    ("part", "text"),
    [
        ("flutter/pubspec.yaml", "name: kuhy_credit\nversion: 0.1.10\n"),
        ("web/package.json", '{\n  "name": "x",\n  "version": "0.1.10",\n}\n'),
    ],
)
def test_a_release_of_one_part_is_the_librarys_release(utils: Path, part: str, text: str) -> None:
    _change(utils, "kuhy_credit/code.py")
    _write(utils / "kuhy_credit" / part, text)
    git(utils, "add", "-A")
    git(utils, "commit", "-q", "-m", "release one part")
    proc = _verify(utils)
    assert proc.returncode == 1
    assert "kuhy-credit-v0.1.10 is not on origin" in proc.stderr
    git(utils, "tag", "kuhy-credit-v0.1.10")
    git(utils, "push", "-q", "--tags", "origin")
    proc = _verify(utils)
    assert proc.returncode == 0, proc.stderr
    assert "ok: kuhy-credit-v0.1.10" in proc.stderr


def test_a_version_without_a_tag_fails(utils: Path) -> None:
    _change(utils, "README.md")
    _write(utils / "sickdays/pyproject.toml", '[project]\nversion = "0.2.0"\n')
    proc = _verify(utils)
    assert proc.returncode == 1
    assert "sickdays-v0.2.0 is not on origin" in proc.stderr

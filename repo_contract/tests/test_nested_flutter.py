"""Repos whose Flutter app sits in a subfolder (app/, apps/app/).

The stack is read at the root, so before this the bootstrap gave such repos an
n/a `run:` and a test_changed.sh that never ran the app's tests (app-store,
cs2-coach, ksiegowosc, pacman-yay-gui; 2026-12-18).
"""

from __future__ import annotations

import os
import subprocess
from pathlib import Path

import pytest

from repo_contract.bootstrap import main, script_plan, with_nested_flutter
from repo_contract.infer import nested_flutter_apps, propose
from repo_contract.stacks import detect_stacks

from .conftest import write
from .flutter_app import track

PUBSPEC = "name: a\ndependencies:\n  flutter:\n    sdk: flutter\n"
FAKE_FLUTTER = '#!/bin/bash\necho "flutter $* in $(basename "$PWD")" >> "$LOG"\n'


def web_app(repo: Path, rel: str = "app") -> None:
    write(repo, f"{rel}/pubspec.yaml", PUBSPEC)
    write(repo, f"{rel}/web/index.html")
    write(repo, f"{rel}/test/a_test.dart")


def commit(repo: Path) -> None:
    track(repo)
    subprocess.run(
        ["git", "-C", str(repo), "-c", "user.name=t", "-c", "user.email=t@t"]
        + ["commit", "-qm", "i"],
        check=True,
    )


@pytest.fixture
def tools(tmp_path_factory: pytest.TempPathFactory) -> Path:
    """A dir outside the repo for the fake flutter and its log."""
    return tmp_path_factory.mktemp("tools")


def run_script(repo: Path, tmp_path: Path) -> tuple[subprocess.CompletedProcess[str], str]:
    """Run the repo's test_changed.sh with a fake `flutter` that logs its calls."""
    bin_dir = tmp_path / "bin"
    write(bin_dir, "flutter", FAKE_FLUTTER, mode=0o755)
    log = tmp_path / "flutter.log"
    env = {**os.environ, "PATH": f"{bin_dir}:{os.environ['PATH']}", "LOG": str(log)}
    done = subprocess.run(
        ["bash", "scripts/test_changed.sh"],
        cwd=repo,
        capture_output=True,
        text=True,
        check=False,
        env=env,
    )
    return done, log.read_text() if log.exists() else ""


def test_only_nested_apps_listed(repo: Path) -> None:
    write(repo, "pubspec.yaml", PUBSPEC)
    write(repo, "web/index.html")
    web_app(repo, "apps/app")
    track(repo)
    assert nested_flutter_apps(repo) == ["apps/app"]


def test_python_lib_with_app_gets_flutter_run(repo: Path) -> None:
    write(repo, "pyproject.toml", "[project]\nname='x'\n")
    web_app(repo)
    track(repo)
    prop = propose(repo, detect_stacks(repo))
    assert prop.values["run"] == "`cd app && flutter run`"
    assert prop.values["test"] != "`cd app && flutter test --reporter=compact`"


def test_script_repo_gets_flutter_test(repo: Path) -> None:
    write(repo, "install.sh", "echo\n")
    web_app(repo)
    track(repo)
    prop = propose(repo, detect_stacks(repo))
    assert prop.values["test"] == "`cd app && flutter test --reporter=compact`"
    assert script_plan(repo, prop) is not None


def test_root_run_sh_wins(repo: Path) -> None:
    write(repo, "run.sh", "echo\n")
    web_app(repo)
    track(repo)
    assert propose(repo, detect_stacks(repo)).values["run"] == "`./run.sh`"


def test_unknown_stack_with_app_uses_shell_template(repo: Path) -> None:
    web_app(repo)
    track(repo)
    prop = propose(repo, [])
    plan = script_plan(repo, prop)
    assert plan is not None and plan.name == "shell.sh"


def test_no_nested_app_leaves_script_alone(repo: Path) -> None:
    assert with_nested_flutter("a\nb\n", repo) == "a\nb\n"


def test_generated_script_tests_the_app_and_then_the_rest(
    repo: Path, tools: Path
) -> None:
    write(repo, "install.sh", "echo\n")
    web_app(repo)
    track(repo)
    assert main(["--repo", str(repo), "--write"]) == 0
    commit(repo)

    write(repo, "app/lib/a.dart", "x\n")
    done, log = run_script(repo, tools)
    assert done.returncode == 0, done.stdout + done.stderr
    assert log == "flutter test --reporter=compact in app\n"
    assert "no changes vs HEAD" in done.stdout  # the root part saw nothing left

    commit(repo)
    write(repo, "README.md", "changed\n")
    done, log = run_script(repo, tools)
    assert done.returncode == 0, done.stdout + done.stderr
    assert log == "flutter test --reporter=compact in app\n"  # not run again
    assert "no shell changes" in done.stdout


def test_generated_script_fails_when_the_app_fails(
    repo: Path, tools: Path
) -> None:
    write(repo, "install.sh", "echo\n")
    web_app(repo)
    track(repo)
    main(["--repo", str(repo), "--write"])
    commit(repo)
    write(repo, "app/lib/a.dart", "x\n")
    write(tools / "bin", "flutter", "#!/bin/bash\nexit 3\n", mode=0o755)
    env = {**os.environ, "PATH": f"{tools / 'bin'}:{os.environ['PATH']}"}
    done = subprocess.run(
        ["bash", "scripts/test_changed.sh"],
        cwd=repo,
        capture_output=True,
        text=True,
        check=False,
        env=env,
    )
    assert done.returncode == 3

"""The launcher of the compiled gates: its cache, and its way back to Python."""

from __future__ import annotations

import os
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
CHECK = ROOT / "scripts" / "check_home_paths.sh"
LAUNCHER = ROOT / "scripts" / "dart_gate.sh"
BAD = 'Path.home() / "todo"\n'


def _run(
    cmd: list[str | Path], cache: Path, **env: str
) -> subprocess.CompletedProcess[str]:
    full = {**os.environ, "XDG_CACHE_HOME": str(cache), **env}
    return subprocess.run(cmd, env=full, capture_output=True, text=True, check=False)


def _fake_dart(folder: Path, body: str) -> str:
    folder.mkdir()
    dart = folder / "dart"
    dart.write_text(f"#!/bin/bash\n{body}\n")
    dart.chmod(0o755)
    return f"{folder}:/usr/bin:/bin"


def test_the_switch_goes_back_to_python(tmp_path: Path) -> None:
    bad = tmp_path / "bad.py"
    bad.write_text(BAD)
    done = _run([CHECK, bad], tmp_path / "cache", UTILS_GATE="python")
    assert done.returncode == 1
    assert "builds ~/todo" in done.stdout
    assert not (tmp_path / "cache").exists()


def test_a_failed_compile_goes_back_to_python(tmp_path: Path) -> None:
    bad = tmp_path / "bad.py"
    bad.write_text(BAD)
    path = _fake_dart(tmp_path / "bin", "echo no luck; exit 1")
    done = _run([CHECK, bad], tmp_path / "cache", PATH=path)
    assert done.returncode == 1
    assert "builds ~/todo" in done.stdout
    assert "no luck" in done.stderr
    assert list((tmp_path / "cache/kuhy-utils/gates").iterdir()) == []


def test_a_compile_that_says_0_and_writes_nothing_goes_back_to_python(
    tmp_path: Path,
) -> None:
    bad = tmp_path / "bad.py"
    bad.write_text(BAD)
    path = _fake_dart(tmp_path / "bin", "echo unionfs failed to mount")
    done = _run([CHECK, bad], tmp_path / "cache", PATH=path)
    assert done.returncode == 1
    assert "builds ~/todo" in done.stdout
    assert "unionfs failed to mount" in done.stderr
    assert list((tmp_path / "cache/kuhy-utils/gates").iterdir()) == []


def test_it_compiles_once_and_passes_arguments_and_exit_code(tmp_path: Path) -> None:
    calls = tmp_path / "calls"
    # `dart compile exe <source> -o <exe>`: writes a program that says its args.
    path = _fake_dart(
        tmp_path / "bin",
        f'echo "$1" >>{calls}\n'
        '[[ "$1" == compile ]] || exit 0\n'
        "printf '#!/bin/bash\\necho \"got $*\"; exit 2\\n' >\"$5\"; chmod +x \"$5\"",
    )
    for _ in range(2):
        done = _run(
            [LAUNCHER, "home_paths_dart", "check_home_paths", "a b", "c"],
            tmp_path / "cache",
            PATH=path,
        )
        assert (done.returncode, done.stdout) == (2, "got a b c\n"), done.stderr
    assert calls.read_text().split() == ["pub", "compile"]


@pytest.mark.skipif(shutil.which("dart") is None, reason="needs dart")
def test_the_real_gate(tmp_path: Path) -> None:
    bad = tmp_path / "bad.py"
    bad.write_text(BAD)
    try:
        done = _run([CHECK, bad], tmp_path / "cache")
    finally:  # the flutter package mounts its SDK in that cache; a left mount stays until the next boot
        sdk = tmp_path / "cache/flutter_sdk"
        while sdk.is_mount():
            subprocess.run(["fusermount", "-u", sdk], check=True)
    assert done.returncode == 1, done.stderr
    assert "builds ~/todo" in done.stdout
    assert [p.name[:17] for p in (tmp_path / "cache/kuhy-utils/gates").iterdir()] == [
        "check_home_paths-"
    ]


def test_warm_compiles_what_the_launchers_name(tmp_path: Path) -> None:
    repo = tmp_path / "repo"
    for name in ("one_dart/bin/used", "one_dart/bin/unused", "two_dart/bin/by_name", "two_dart/bin/other"):
        program = repo / f"{name}.dart"
        program.parent.mkdir(parents=True, exist_ok=True)
        program.write_text("void main() {}\n")
    for package in ("one_dart", "two_dart"):
        (repo / package / "lib").mkdir()
        (repo / package / "pubspec.yaml").write_text(f"name: {package}\n")
    (repo / "scripts/tests").mkdir(parents=True)
    gate = repo / "scripts/dart_gate.sh"
    shutil.copy(LAUNCHER, gate)
    (repo / "scripts/use.sh").write_text('"$HERE/dart_gate.sh" \\\n    one_dart used "$@"\n')
    (repo / "scripts/names.sh").write_text('dart_gate.sh two_dart "${NAME//-/_}" "$@"\n')
    (repo / "scripts/tests/test_it.sh").write_text("dart_gate.sh one_dart unused\n")
    subprocess.run(["git", "init", "-q", repo], check=True)
    subprocess.run(["git", "-C", repo, "add", "-A"], check=True)
    path = _fake_dart(
        tmp_path / "bin",
        '[[ "$1" == compile ]] || exit 0\nprintf "#!/bin/bash\\necho ran" >"$5"; chmod +x "$5"',
    )
    first = _run([gate, "--warm"], tmp_path / "cache", PATH=path)
    assert (first.returncode, first.stderr) == (0, "")
    assert first.stdout.splitlines() == ["compiled one_dart used", "compiled two_dart by_name", "compiled two_dart other"]
    again = _run([gate, "--warm"], tmp_path / "cache", PATH=path)
    assert (again.returncode, again.stdout, again.stderr) == (0, "", "")
    python = _run([gate, "--warm"], tmp_path / "other", PATH=path, UTILS_GATE="python")
    assert (python.returncode, python.stdout) == (0, "")
    assert not (tmp_path / "other").exists()

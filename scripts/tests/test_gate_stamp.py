"""gate_stamp.sh step / full --list: the heavy gate split into <60 s calls.

Each test builds a throwaway git repo whose manual-stage hooks are
`language: system` with `entry: true` / `entry: false`, so pre-commit runs
offline in well under a second and the only thing under test is the stamp
bookkeeping. Every hook is `always_run` -- a hook with no matching files is
"Skipped" with exit 0, which would let `entry: false` pass.
"""

from __future__ import annotations

import os
import subprocess
from pathlib import Path

import pytest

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


def _git(repo: Path, *args: str) -> str:
    return subprocess.run(
        ["git", *args], cwd=repo, check=True, capture_output=True, text=True
    ).stdout.strip()


def _gate(repo: Path, *args: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["bash", str(SCRIPT), *args],
        cwd=repo,
        check=False,
        capture_output=True,
        text=True,
    )


def _make_repo(path: Path, config: str) -> Path:
    path.mkdir()
    _git(path, "init", "-q", "-b", "main")
    _git(path, "config", "user.name", "t")
    _git(path, "config", "user.email", "t@example.invalid")
    (path / ".pre-commit-config.yaml").write_text(config, encoding="utf-8")
    (path / "f.txt").write_text("x\n", encoding="utf-8")
    _git(path, "add", ".")
    _git(path, "commit", "-q", "-m", "init")
    return path


@pytest.fixture
def repo(tmp_path: Path) -> Path:
    return _make_repo(tmp_path / "r", CONFIG)


def _git_dir(repo: Path) -> Path:
    return (repo / _git(repo, "rev-parse", "--git-dir")).resolve()


def _tree(repo: Path) -> str:
    return _git(repo, "rev-parse", "HEAD^{tree}")


def test_full_list_prints_manual_ids_only(repo: Path) -> None:
    res = _gate(repo, "full", "--list")
    assert res.returncode == 0, res.stderr
    assert res.stdout.splitlines() == ["ok-a", "ok-b", "bad"]


def test_list_counts_unstaged_hooks_when_default_stages_is_absent(
    tmp_path: Path,
) -> None:
    # pre-commit treats a missing default_stages as "every stage", so a hook
    # without `stages` runs under --hook-stage manual and must be a step too.
    config = CONFIG.replace("default_stages: [pre-commit]\n", "")
    r = _make_repo(tmp_path / "nodefault", config)
    res = _gate(r, "full", "--list")
    assert res.stdout.splitlines() == ["ok-a", "ok-b", "bad", "commit-only"]


def test_list_counts_unstaged_hooks_when_default_stages_has_manual(
    tmp_path: Path,
) -> None:
    config = CONFIG.replace("[pre-commit]", "[pre-commit, manual]")
    r = _make_repo(tmp_path / "withmanual", config)
    res = _gate(r, "full", "--list")
    assert "commit-only" in res.stdout.splitlines()


def test_step_records_and_reports_missing_ids(repo: Path) -> None:
    res = _gate(repo, "step", "ok-a")
    assert res.returncode == 0, res.stdout + res.stderr
    steps = (_git_dir(repo) / "gate-steps").read_text(encoding="utf-8")
    assert f"{_tree(repo)} ok-a" in steps.splitlines()
    assert "ok-b" in res.stdout
    assert "bad" in res.stdout
    assert not (_git_dir(repo) / "gate-stamp").exists()


def test_rerunning_a_step_does_not_duplicate_its_record(repo: Path) -> None:
    _gate(repo, "step", "ok-a")
    _gate(repo, "step", "ok-a")
    steps = (_git_dir(repo) / "gate-steps").read_text(encoding="utf-8")
    assert steps.splitlines().count(f"{_tree(repo)} ok-a") == 1


def test_a_failing_step_records_nothing(repo: Path) -> None:
    res = _gate(repo, "step", "bad")
    assert res.returncode != 0
    steps = _git_dir(repo) / "gate-steps"
    assert not steps.exists() or "bad" not in steps.read_text(encoding="utf-8")
    assert not (_git_dir(repo) / "gate-stamp").exists()


def test_stamp_appears_only_after_every_manual_id_passes(tmp_path: Path) -> None:
    config = CONFIG.replace('entry: "false"', 'entry: "true"')
    r = _make_repo(tmp_path / "allgreen", config)
    stamp = _git_dir(r) / "gate-stamp"
    for hook in ("ok-a", "ok-b"):
        assert _gate(r, "step", hook).returncode == 0
        assert not stamp.exists()
    res = _gate(r, "step", "bad")
    assert res.returncode == 0, res.stdout + res.stderr
    assert stamp.read_text(encoding="utf-8").split()[0] == _tree(r)
    assert "recorded tree" in res.stdout
    assert _gate(r, "check").returncode == 0


def test_step_on_a_dirty_tree_is_refused(repo: Path) -> None:
    (repo / "f.txt").write_text("changed\n", encoding="utf-8")
    res = _gate(repo, "step", "ok-a")
    assert res.returncode == 2
    assert "differs from HEAD" in res.stderr
    assert not (_git_dir(repo) / "gate-steps").exists()


def test_step_with_an_unknown_id_is_refused(repo: Path) -> None:
    for hook in ("nope", "commit-only"):
        res = _gate(repo, "step", hook)
        assert res.returncode == 2
        assert "not a manual-stage hook" in res.stderr
    assert not (_git_dir(repo) / "gate-steps").exists()


def test_step_without_an_id_is_refused(repo: Path) -> None:
    res = _gate(repo, "step")
    assert res.returncode == 2


def test_step_in_a_linked_worktree_shares_the_common_git_dir(repo: Path) -> None:
    # A stamp written from one worktree must satisfy a pre-push check in
    # another (the nolimit.red "no stamp" rejection), so records live in the
    # common git dir, not the per-worktree one.
    wt = repo.parent / "wt"
    _git(repo, "worktree", "add", "-q", str(wt))
    res = _gate(wt, "step", "ok-a")
    assert res.returncode == 0, res.stdout + res.stderr
    assert (repo / ".git/gate-steps").exists()
    assert not (repo / ".git/worktrees/wt/gate-steps").exists()


# ---- input-keyed skip ------------------------------------------------------

COUNTING = """\
default_stages: [pre-commit]
repos:
  - repo: local
    hooks:
      - id: count
        name: count
        entry: bash -c 'echo run >> "$COUNT_FILE"'
        language: system
        pass_filenames: false
        always_run: true
        stages: [manual]
"""


def _counting_repo(tmp_path: Path, inputs: str | None) -> Path:
    r = _make_repo(tmp_path / "c", COUNTING)
    (r / "src").mkdir()
    (r / "src/a.py").write_text("a\n", encoding="utf-8")
    if inputs is not None:
        (r / ".gate-inputs").write_text(inputs, encoding="utf-8")
    _git(r, "add", ".")
    _git(r, "commit", "-q", "-m", "inputs")
    return r


def _step_runs(r: Path, count: Path) -> int:
    res = subprocess.run(
        ["bash", str(SCRIPT), "step", "count"],
        cwd=r,
        check=False,
        capture_output=True,
        text=True,
        env={**os.environ, "COUNT_FILE": str(count)},
    )
    assert res.returncode == 0, res.stdout + res.stderr
    return len(count.read_text().splitlines()) if count.exists() else 0


def _commit(r: Path, rel: str, text: str) -> None:
    (r / rel).write_text(text, encoding="utf-8")
    _git(r, "add", rel)
    _git(r, "commit", "-q", "-m", rel)


def test_a_listed_hook_is_skipped_when_its_inputs_already_passed(
    tmp_path: Path,
) -> None:
    r = _counting_repo(tmp_path, "count: src\n")
    count = tmp_path / "count.txt"
    assert _step_runs(r, count) == 1
    _commit(r, "f.txt", "unrelated change\n")
    assert _step_runs(r, count) == 1  # skipped, yet recorded for the new tree
    steps = (_git_dir(r) / "gate-steps").read_text(encoding="utf-8")
    assert f"{_tree(r)} count" in steps.splitlines()
    _commit(r, "src/a.py", "changed input\n")
    assert _step_runs(r, count) == 2


def test_a_dropped_path_does_not_rerun_the_hook(tmp_path: Path) -> None:
    r = _counting_repo(tmp_path, "count: src !src/version.txt !src/gen/\n")
    (r / "src/gen").mkdir()
    _commit(r, "src/gen/out.txt", "built\n")
    count = tmp_path / "count.txt"
    assert _step_runs(r, count) == 1
    _commit(r, "src/version.txt", "1.0.1\n")  # each commit bumps it
    _commit(r, "src/gen/out.txt", "rebuilt\n")
    assert _step_runs(r, count) == 1
    _commit(r, "src/a.py", "changed input\n")
    assert _step_runs(r, count) == 2


def test_an_unlisted_hook_runs_on_every_new_tree(tmp_path: Path) -> None:
    r = _counting_repo(tmp_path, None)
    count = tmp_path / "count.txt"
    assert _step_runs(r, count) == 1
    _commit(r, "f.txt", "unrelated change\n")
    assert _step_runs(r, count) == 2


def test_editing_the_inputs_list_or_config_reruns_the_hook(tmp_path: Path) -> None:
    r = _counting_repo(tmp_path, "count: src\n")
    count = tmp_path / "count.txt"
    assert _step_runs(r, count) == 1
    _commit(r, ".gate-inputs", "count: src f.txt\n")
    assert _step_runs(r, count) == 2
    _commit(r, ".pre-commit-config.yaml", COUNTING + "# touched\n")
    assert _step_runs(r, count) == 3


def test_an_external_repo_input_counts_its_uncommitted_edits(tmp_path: Path) -> None:
    ext = _make_repo(tmp_path / "ext", "x: 1\n")
    r = _counting_repo(tmp_path, f"count: src {ext}\n")
    count = tmp_path / "count.txt"
    assert _step_runs(r, count) == 1
    _commit(r, "f.txt", "unrelated change\n")
    assert _step_runs(r, count) == 1
    (ext / "f.txt").write_text("edited, not committed\n", encoding="utf-8")
    _commit(r, "f.txt", "another unrelated change\n")
    assert _step_runs(r, count) == 2


def test_a_failing_listed_hook_is_not_remembered_as_green(tmp_path: Path) -> None:
    r = _make_repo(tmp_path / "f", CONFIG)
    _commit(r, ".gate-inputs", "bad: f.txt\n")
    assert _gate(r, "step", "bad").returncode != 0
    green = _git_dir(r) / "gate-green"
    assert not green.exists() or "bad" not in green.read_text(encoding="utf-8")
    assert _gate(r, "step", "bad").returncode != 0


def test_full_hints_at_step(repo: Path) -> None:
    res = _gate(repo, "full")
    assert "step" in res.stdout.splitlines()[0]
    assert res.returncode != 0  # `bad` fails, so no stamp
    assert not (_git_dir(repo) / "gate-stamp").exists()


def test_check_failure_mentions_list_and_step(repo: Path) -> None:
    res = _gate(repo, "check")
    assert res.returncode == 1
    assert "full --list" in res.stderr
    assert "step <id>" in res.stderr


# N hooks that only sleep: side by side the run must finish far below
# N * sleep, and every one of the N concurrent records must survive (without
# the flock in `step`, two records racing on gate-steps.tmp lose one).
def _slow_config(n: int, sleep: float = 0.6) -> str:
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


def test_steps_runs_in_parallel_and_stamps(tmp_path: Path) -> None:
    import time

    r = _make_repo(tmp_path / "par", _slow_config(8))
    t0 = time.monotonic()
    res = _gate(r, "steps")
    elapsed = time.monotonic() - t0
    assert res.returncode == 0, res.stdout + res.stderr
    # slow-0 alone, then 7 at once: ~2 sleeps (+ pre-commit start-up), not 8.
    assert elapsed < 8 * 0.6, elapsed
    steps = (_git_dir(r) / "gate-steps").read_text(encoding="utf-8").splitlines()
    assert sorted(steps) == sorted(f"{_tree(r)} slow-{i}" for i in range(8))
    assert (_git_dir(r) / "gate-stamp").read_text(encoding="utf-8").split()[0] == _tree(r)
    assert "every step passed" in res.stdout
    assert _gate(r, "check").returncode == 0


def test_steps_job_cap_is_respected(tmp_path: Path) -> None:
    r = _make_repo(tmp_path / "cap", _slow_config(4, 0.1))
    res = _gate(r, "steps", "-j", "1")
    assert res.returncode == 0, res.stdout + res.stderr
    assert "3 step(s), 1 at a time" in res.stdout


def test_steps_reports_failure_with_log_tail(repo: Path) -> None:
    res = _gate(repo, "steps")
    assert res.returncode == 1
    assert "FAIL" in res.stdout
    assert "---- bad (exit 1)" in res.stdout
    assert (_git_dir(repo) / "gate-logs" / "bad.log").exists()
    assert not (_git_dir(repo) / "gate-stamp").exists()
    steps = (_git_dir(repo) / "gate-steps").read_text(encoding="utf-8")
    assert f"{_tree(repo)} ok-b" in steps.splitlines()


def test_steps_skips_the_rest_when_the_first_fails(tmp_path: Path) -> None:
    config = CONFIG.replace('entry: "true"', 'entry: "false"', 1)
    r = _make_repo(tmp_path / "firstbad", config)
    res = _gate(r, "steps")
    assert res.returncode == 1
    assert "SKIP" in res.stdout
    assert not (_git_dir(r) / "gate-logs" / "ok-b.log").exists()


def test_steps_reruns_only_missing_ids(repo: Path) -> None:
    assert _gate(repo, "step", "ok-a").returncode == 0
    res = _gate(repo, "steps")
    assert "ok-a" not in res.stdout
    assert "2 step(s)" in res.stdout


def test_steps_when_all_recorded_writes_the_stamp(tmp_path: Path) -> None:
    r = _make_repo(tmp_path / "done", _slow_config(2, 0))
    assert _gate(r, "steps").returncode == 0
    (_git_dir(r) / "gate-stamp").unlink()
    res = _gate(r, "steps")
    assert res.returncode == 0, res.stdout + res.stderr
    assert "already passed" in res.stdout
    assert (_git_dir(r) / "gate-stamp").exists()


def test_steps_refuses_a_dirty_tree_and_bad_flags(repo: Path) -> None:
    assert _gate(repo, "steps", "-j", "0").returncode == 2
    assert _gate(repo, "steps", "--bogus").returncode == 2
    (repo / "f.txt").write_text("changed\n", encoding="utf-8")
    res = _gate(repo, "steps")
    assert res.returncode == 2
    assert "differs from HEAD" in res.stderr

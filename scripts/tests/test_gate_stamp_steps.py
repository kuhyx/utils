"""gate_stamp.sh with several gates at once: worktrees, and `steps` in parallel."""

from __future__ import annotations

from pathlib import Path

from gate_stamp_repo import CONFIG, gate, git, git_dir, make_repo, slow_config, tree


def test_two_worktrees_gate_side_by_side(tmp_path: Path) -> None:
    """Interleaved steps on two trees stamp both; neither wipes the other."""
    r = make_repo(tmp_path / "r", slow_config(2, 0))
    wt = tmp_path / "wt"
    git(r, "worktree", "add", "-q", "-b", "other", str(wt))
    (wt / "f").write_text("x", encoding="utf-8")
    git(wt, "add", "f")
    git(wt, "commit", "-qm", "f", "--no-verify")
    ids = gate(r, "full", "--list").stdout.split()
    for hook in ids:
        for where in (r, wt):
            assert gate(where, "step", hook).returncode == 0
    assert gate(r, "check").returncode == 0
    assert gate(wt, "check").returncode == 0
    stamps = (git_dir(r) / "gate-stamp").read_text(encoding="utf-8").splitlines()
    assert [line.split()[0] for line in stamps] == [tree(wt), tree(r)]


def test_the_shared_records_stay_bounded(tmp_path: Path) -> None:
    r = make_repo(tmp_path / "r", slow_config(1, 0))
    old = [f"{n:040x} s" for n in range(600)]
    for name in ("gate-steps", "gate-stamp"):
        (git_dir(r) / name).write_text("\n".join(old) + "\n", encoding="utf-8")
    hook = gate(r, "full", "--list").stdout.strip()
    assert gate(r, "step", hook).returncode == 0
    steps = (git_dir(r) / "gate-steps").read_text(encoding="utf-8").splitlines()
    assert steps == [*old[-500:], f"{tree(r)} {hook}"]
    stamps = (git_dir(r) / "gate-stamp").read_text(encoding="utf-8").splitlines()
    assert len(stamps) == 20
    assert stamps[0].split()[0] == tree(r)


def test_steps_runs_in_parallel_and_stamps(tmp_path: Path) -> None:
    import time

    r = make_repo(tmp_path / "par", slow_config(8))
    t0 = time.monotonic()
    res = gate(r, "steps")
    elapsed = time.monotonic() - t0
    assert res.returncode == 0, res.stdout + res.stderr
    # slow-0 alone, then 7 at once: ~2 sleeps (+ pre-commit start-up), not 8.
    assert elapsed < 8 * 0.6, elapsed
    steps = (git_dir(r) / "gate-steps").read_text(encoding="utf-8").splitlines()
    assert sorted(steps) == sorted(f"{tree(r)} slow-{i}" for i in range(8))
    assert (git_dir(r) / "gate-stamp").read_text(encoding="utf-8").split()[0] == tree(r)
    assert "every step passed" in res.stdout
    assert gate(r, "check").returncode == 0


def test_steps_job_cap_is_respected(tmp_path: Path) -> None:
    r = make_repo(tmp_path / "cap", slow_config(4, 0.1))
    res = gate(r, "steps", "-j", "1")
    assert res.returncode == 0, res.stdout + res.stderr
    assert "3 step(s), 1 at a time" in res.stdout


def test_steps_reports_failure_with_log_tail(repo: Path) -> None:
    res = gate(repo, "steps")
    assert res.returncode == 1
    assert "FAIL" in res.stdout
    assert "---- bad (exit 1)" in res.stdout
    assert (git_dir(repo) / "gate-logs" / tree(repo)[:12] / "bad.log").exists()
    assert not (git_dir(repo) / "gate-stamp").exists()
    steps = (git_dir(repo) / "gate-steps").read_text(encoding="utf-8")
    assert f"{tree(repo)} ok-b" in steps.splitlines()


def test_steps_skips_the_rest_when_the_first_fails(tmp_path: Path) -> None:
    config = CONFIG.replace('entry: "true"', 'entry: "false"', 1)
    r = make_repo(tmp_path / "firstbad", config)
    res = gate(r, "steps")
    assert res.returncode == 1
    assert "SKIP" in res.stdout
    assert not (git_dir(r) / "gate-logs" / "ok-b.log").exists()


def test_steps_reruns_only_missing_ids(repo: Path) -> None:
    assert gate(repo, "step", "ok-a").returncode == 0
    res = gate(repo, "steps")
    assert "ok-a" not in res.stdout
    assert "2 step(s)" in res.stdout


def test_steps_when_all_recorded_writes_the_stamp(tmp_path: Path) -> None:
    r = make_repo(tmp_path / "done", slow_config(2, 0))
    assert gate(r, "steps").returncode == 0
    (git_dir(r) / "gate-stamp").unlink()
    res = gate(r, "steps")
    assert res.returncode == 0, res.stdout + res.stderr
    assert "already passed" in res.stdout
    assert (git_dir(r) / "gate-stamp").exists()


def test_steps_refuses_a_dirty_tree_and_bad_flags(repo: Path) -> None:
    assert gate(repo, "steps", "-j", "0").returncode == 2
    assert gate(repo, "steps", "--bogus").returncode == 2
    (repo / "f.txt").write_text("changed\n", encoding="utf-8")
    res = gate(repo, "steps")
    assert res.returncode == 2
    assert "differs from HEAD" in res.stderr

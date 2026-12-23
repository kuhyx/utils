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

from gate_stamp_repo import CONFIG, SCRIPT, gate, git, git_dir, make_repo, tree


def test_full_list_prints_manual_ids_only(repo: Path) -> None:
    res = gate(repo, "full", "--list")
    assert res.returncode == 0, res.stderr
    assert res.stdout.splitlines() == ["ok-a", "ok-b", "bad"]


def test_list_counts_unstaged_hooks_when_default_stages_is_absent(
    tmp_path: Path,
) -> None:
    # pre-commit treats a missing default_stages as "every stage", so a hook
    # without `stages` runs under --hook-stage manual and must be a step too.
    config = CONFIG.replace("default_stages: [pre-commit]\n", "")
    r = make_repo(tmp_path / "nodefault", config)
    res = gate(r, "full", "--list")
    assert res.stdout.splitlines() == ["ok-a", "ok-b", "bad", "commit-only"]


def test_list_counts_unstaged_hooks_when_default_stages_has_manual(
    tmp_path: Path,
) -> None:
    config = CONFIG.replace("[pre-commit]", "[pre-commit, manual]")
    r = make_repo(tmp_path / "withmanual", config)
    res = gate(r, "full", "--list")
    assert "commit-only" in res.stdout.splitlines()


def test_step_records_and_reports_missing_ids(repo: Path) -> None:
    res = gate(repo, "step", "ok-a")
    assert res.returncode == 0, res.stdout + res.stderr
    steps = (git_dir(repo) / "gate-steps").read_text(encoding="utf-8")
    assert f"{tree(repo)} ok-a" in steps.splitlines()
    assert "ok-b" in res.stdout
    assert "bad" in res.stdout
    assert not (git_dir(repo) / "gate-stamp").exists()


def test_rerunning_a_step_does_not_duplicate_its_record(repo: Path) -> None:
    gate(repo, "step", "ok-a")
    gate(repo, "step", "ok-a")
    steps = (git_dir(repo) / "gate-steps").read_text(encoding="utf-8")
    assert steps.splitlines().count(f"{tree(repo)} ok-a") == 1


def test_a_failing_step_records_nothing(repo: Path) -> None:
    res = gate(repo, "step", "bad")
    assert res.returncode != 0
    steps = git_dir(repo) / "gate-steps"
    assert not steps.exists() or "bad" not in steps.read_text(encoding="utf-8")
    assert not (git_dir(repo) / "gate-stamp").exists()


def test_stamp_appears_only_after_every_manual_id_passes(tmp_path: Path) -> None:
    config = CONFIG.replace('entry: "false"', 'entry: "true"')
    r = make_repo(tmp_path / "allgreen", config)
    stamp = git_dir(r) / "gate-stamp"
    for hook in ("ok-a", "ok-b"):
        assert gate(r, "step", hook).returncode == 0
        assert not stamp.exists()
    res = gate(r, "step", "bad")
    assert res.returncode == 0, res.stdout + res.stderr
    assert stamp.read_text(encoding="utf-8").split()[0] == tree(r)
    assert "recorded tree" in res.stdout
    assert gate(r, "check").returncode == 0


def test_step_on_a_dirty_tree_is_refused(repo: Path) -> None:
    (repo / "f.txt").write_text("changed\n", encoding="utf-8")
    res = gate(repo, "step", "ok-a")
    assert res.returncode == 2
    assert "differs from HEAD" in res.stderr
    assert not (git_dir(repo) / "gate-steps").exists()


def test_step_with_an_unknown_id_is_refused(repo: Path) -> None:
    for hook in ("nope", "commit-only"):
        res = gate(repo, "step", hook)
        assert res.returncode == 2
        assert "not a manual-stage hook" in res.stderr
    assert not (git_dir(repo) / "gate-steps").exists()


def test_step_without_an_id_is_refused(repo: Path) -> None:
    res = gate(repo, "step")
    assert res.returncode == 2


def test_step_in_a_linked_worktree_shares_the_common_git_dir(repo: Path) -> None:
    # A stamp written from one worktree must satisfy a pre-push check in
    # another (the nolimit.red "no stamp" rejection), so records live in the
    # common git dir, not the per-worktree one.
    wt = repo.parent / "wt"
    git(repo, "worktree", "add", "-q", str(wt))
    res = gate(wt, "step", "ok-a")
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
    r = make_repo(tmp_path / "c", COUNTING)
    (r / "src").mkdir()
    (r / "src/a.py").write_text("a\n", encoding="utf-8")
    if inputs is not None:
        (r / ".gate-inputs").write_text(inputs, encoding="utf-8")
    git(r, "add", ".")
    git(r, "commit", "-q", "-m", "inputs")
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
    git(r, "add", rel)
    git(r, "commit", "-q", "-m", rel)


def test_a_listed_hook_is_skipped_when_its_inputs_already_passed(
    tmp_path: Path,
) -> None:
    r = _counting_repo(tmp_path, "count: src\n")
    count = tmp_path / "count.txt"
    assert _step_runs(r, count) == 1
    _commit(r, "f.txt", "unrelated change\n")
    assert _step_runs(r, count) == 1  # skipped, yet recorded for the new tree
    steps = (git_dir(r) / "gate-steps").read_text(encoding="utf-8")
    assert f"{tree(r)} count" in steps.splitlines()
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
    ext = make_repo(tmp_path / "ext", "x: 1\n")
    r = _counting_repo(tmp_path, f"count: src {ext}\n")
    count = tmp_path / "count.txt"
    assert _step_runs(r, count) == 1
    _commit(r, "f.txt", "unrelated change\n")
    assert _step_runs(r, count) == 1
    (ext / "f.txt").write_text("edited, not committed\n", encoding="utf-8")
    _commit(r, "f.txt", "another unrelated change\n")
    assert _step_runs(r, count) == 2


def test_a_failing_listed_hook_is_not_remembered_as_green(tmp_path: Path) -> None:
    r = make_repo(tmp_path / "f", CONFIG)
    _commit(r, ".gate-inputs", "bad: f.txt\n")
    assert gate(r, "step", "bad").returncode != 0
    green = git_dir(r) / "gate-green"
    assert not green.exists() or "bad" not in green.read_text(encoding="utf-8")
    assert gate(r, "step", "bad").returncode != 0


def test_full_hints_at_step(repo: Path) -> None:
    res = gate(repo, "full")
    assert "step" in res.stdout.splitlines()[0]
    assert res.returncode != 0  # `bad` fails, so no stamp
    assert not (git_dir(repo) / "gate-stamp").exists()


def test_check_failure_mentions_list_and_step(repo: Path) -> None:
    res = gate(repo, "check")
    assert res.returncode == 1
    assert "full --list" in res.stderr
    assert "step <id>" in res.stderr


def _gated_then(repo: Path, **files: str | None) -> subprocess.CompletedProcess[str]:
    """Stamp HEAD, commit `files` on top (None deletes one), then `check`."""
    gate(repo, "write")
    for name, text in files.items():
        path = repo / name
        if text is None:
            path.unlink()
        else:
            path.parent.mkdir(exist_ok=True)
            path.write_text(text, encoding="utf-8")
    git(repo, "add", "-A")
    git(repo, "commit", "-q", "-m", "next")
    return gate(repo, "check")


def test_an_added_or_edited_licence_text_needs_no_second_gate(repo: Path) -> None:
    added = _gated_then(repo, LICENSE="MIT\n")
    assert added.returncode == 0, added.stderr
    assert "plus a licence text" in added.stdout
    assert _gated_then(repo, LICENSE="MIT, 2027\n").returncode == 0


def test_a_licence_text_does_not_carry_other_changes_through(repo: Path) -> None:
    assert _gated_then(repo, LICENSE="MIT\n", **{"f.txt": "y\n"}).returncode == 1


def test_a_deleted_nested_or_licence_like_file_still_needs_the_gate(repo: Path) -> None:
    assert _gated_then(repo, **{"lib/LICENSE": "MIT\n"}).returncode == 1
    assert _gated_then(repo, **{"LICENSE.py": "x = 1\n"}).returncode == 1
    _gated_then(repo, LICENSE="MIT\n", **{"f.txt": "y\n"})
    assert _gated_then(repo, LICENSE=None).returncode == 1

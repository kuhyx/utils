"""A repo with a GitHub workflow breaks the contract; one without does not."""

from pathlib import Path

from repo_contract.no_actions import problems


def test_a_repo_with_no_workflow_is_fine(tmp_path: Path) -> None:
    """Other files under .github are no workflows."""
    (tmp_path / ".github").mkdir()
    (tmp_path / ".github" / "FUNDING.yml").write_text("github: kuhyx\n")
    assert problems(tmp_path) == []


def test_each_workflow_is_named(tmp_path: Path) -> None:
    """Both spellings of the file ending count, and the text says what to do."""
    folder = tmp_path / ".github" / "workflows"
    folder.mkdir(parents=True)
    (folder / "ci.yml").write_text("on: push\n")
    (folder / "nightly.yaml").write_text("on: push\n")
    found = problems(tmp_path)
    assert [line.split(":")[0] for line in found] == [
        ".github/workflows/ci.yml",
        ".github/workflows/nightly.yaml",
    ]
    assert "delete it" in found[0]

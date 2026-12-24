"""A CI job without `timeout-minutes` breaks the contract."""

from __future__ import annotations

from pathlib import Path

from repo_contract.check import violations
from repo_contract.ci_limits import jobs_without_limit, problems

from .conftest import good_repo, write

UTILS = Path(__file__).resolve().parents[2]

WORKFLOW = """name: ci
on:
  push:
    branches: [main]

env:
  runs-on: not-a-job

jobs:  # two checks and a call
  # a comment
  limited:
    name: limited
    runs-on: ubuntu-latest
    timeout-minutes: 5
    steps:
      - uses: actions/checkout@v4
        with:
          fetch-depth: 0

  free:
    runs-on: ubuntu-latest
    steps:
      - name: a step's own limit is not the job's
        timeout-minutes: 5
        run: |
          make test
  "quoted":
    runs-on:
      group: big
    steps: []
  called:
    uses: ./.github/workflows/other.yml

permissions:
  contents: read
"""


def test_names_each_job_without_a_limit() -> None:
    assert jobs_without_limit(WORKFLOW) == ["free", "quoted"]


def test_indent_width_does_not_matter() -> None:
    text = "jobs:\n    a:\n        runs-on: x\n    b:\n        runs-on: x\n        timeout-minutes: 5\n"
    assert jobs_without_limit(text) == ["a"]


def test_text_without_jobs_is_fine() -> None:
    assert jobs_without_limit("name: x\n") == []


def test_the_contract_reports_the_file_and_the_job(repo: Path) -> None:
    good_repo(repo)
    assert violations(repo)[0] == []
    write(repo, ".github/workflows/ci.yml", WORKFLOW)
    write(repo, ".github/workflows/b.yaml", "jobs:\n  z:\n    runs-on: ubuntu-latest\n")
    found = violations(repo)[0]
    assert found == problems(repo)
    assert [f.split(" has no")[0] for f in found] == [
        ".github/workflows/b.yaml: job 'z'",
        ".github/workflows/ci.yml: job 'free'",
        ".github/workflows/ci.yml: job 'quoted'",
    ]


def test_the_workflows_utils_hands_out_have_limits() -> None:
    handed_out = [
        *(UTILS / "repo_contract/templates").glob("*.yml"),
        UTILS / "dep_freshness/templates/workflow.yml",
    ]
    assert len(handed_out) == 3
    for path in handed_out:
        assert jobs_without_limit(path.read_text(encoding="utf-8")) == [], path

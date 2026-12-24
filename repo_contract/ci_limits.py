"""Every CI job says how long it may run (kuhy, 2026-12-24).

GitHub stops a job without `timeout-minutes` only after 6 hours, so one hung test
holds a runner, and the queue behind it, for that long. A job that only calls
another workflow has no `runs-on` and takes its limit from there.

Read line by line, not as YAML: the CI runner of the repo-contract workflow
installs nothing, and the stdlib has no YAML parser.
"""

from __future__ import annotations

import re
from pathlib import Path

from repo_contract.sources import read_text

WORKFLOWS = Path(".github/workflows")
_JOBS = re.compile(r"""^["']?jobs["']?:\s*(#.*)?$""")
_KEY = re.compile(r"""^(\s+)["']?([\w-]+)["']?:(\s|$)""")


def jobs_without_limit(text: str) -> list[str]:
    """Names of the jobs in one workflow that set `runs-on` but no `timeout-minutes`."""
    keys: dict[str, set[str]] = {}
    in_jobs = False
    job, job_indent, key_indent = "", 0, 0
    for line in text.splitlines():
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        if not line[0].isspace():
            in_jobs = bool(_JOBS.match(line))
            continue
        found = _KEY.match(line)
        if not in_jobs or not found:
            continue
        indent, key = len(found[1]), found[2]
        job_indent = job_indent or indent
        if indent == job_indent:
            job, key_indent = key, 0
            keys[job] = set()
            continue
        key_indent = key_indent or indent
        if indent == key_indent:
            keys[job].add(key)
    return [j for j, k in keys.items() if "runs-on" in k and "timeout-minutes" not in k]


def problems(repo: Path) -> list[str]:
    """Repo-contract violations about CI jobs without a time limit."""
    return [
        (
            f"{path.relative_to(repo)}: job '{job}' has no time limit: add "
            "`timeout-minutes: 5` under its runs-on (10 with Flutter, 30 for an app "
            "build), or rebase if main has it"
        )
        for path in sorted((repo / WORKFLOWS).glob("*.y*ml"))
        for job in jobs_without_limit(read_text(path))
    ]

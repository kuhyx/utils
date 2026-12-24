"""No repo uses GitHub Actions (kuhy, 2026-12-24).

Nothing may rest on GitHub's free minutes, in public repos too. The checks are
git hooks, the full tests run each night on kuhy's PC (todoImplementer,
`nolimit/nightly.py`, "The night run" in its DOCS-nolimit.md), and the
app store builds and ships the apps (`~/src/app-store/scripts/store.sh`).
Actions is also switched off on GitHub for each repo, so a workflow added here
would never run and only look like a safety net.
"""

from __future__ import annotations

from pathlib import Path

WORKFLOWS = Path(".github/workflows")


def problems(repo: Path) -> list[str]:
    """One repo-contract violation per GitHub workflow file."""
    return [
        (
            f"{path.relative_to(repo)}: delete it: kuhy's repos use no GitHub "
            "Actions. A check is a git hook, a full test run is the PC's "
            "night run (the `nightly:` bullet of CLAUDE.md)"
        )
        for path in sorted((repo / WORKFLOWS).glob("*.y*ml"))
    ]

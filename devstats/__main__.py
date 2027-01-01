"""`python -m devstats compare` entry point: the compiled devstats_dart when there is one."""

from pathlib import Path

from dart_twin import hand_over

hand_over("devstats_dart", "devstats", DEVSTATS_DOC=str(Path(__file__).resolve().with_name("DOCS-comparison.md")))

from devstats.cli import main  # noqa: E402 - only the Python way needs it

raise SystemExit(main())

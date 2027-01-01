"""The programs of this folder keep their paths and run `../site_app_dart`.

36 repos and the build queue call them by path.
"""

from __future__ import annotations

import dart_twin


def hand_over(command: str) -> None:
    """End this process with the exit code of the Dart twin; return when there is none."""
    dart_twin.hand_over("site_app_dart", "site_app", command, SITE_APP_UTILS=str(dart_twin.UTILS))

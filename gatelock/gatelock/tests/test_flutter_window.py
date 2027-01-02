# Copyright (c) 2027 Krzysztof Rudnicki
"""The line between a lock in Python and its window in Flutter."""

from __future__ import annotations

import sys
from typing import TYPE_CHECKING

import pytest

from gatelock import flutter_window
from gatelock.flutter_window import FlutterWindow, WindowDiedError

if TYPE_CHECKING:
    from collections.abc import Callable

ECHO = """
import json, sys
print("flutter: hello", flush=True)
print("[1]", flush=True)
for line in sys.stdin:
    said = json.loads(line)
    if said.get("close"):
        break
    print(json.dumps({"event": "saw", "state": said["state"]}), flush=True)
"""


@pytest.fixture
def start() -> Callable[[str], FlutterWindow]:
    """Start a window that is only a few lines of Python."""
    return lambda code: FlutterWindow([sys.executable, "-c", code])


def test_shows_each_state_once_and_hears_what_he_did(
    start: Callable[[str], FlutterWindow],
) -> None:
    window = start(ECHO)
    assert window.pid > 0
    window.show({"title": "Zażółć"})
    window.show({"title": "Zażółć"})
    assert window.wait(10) == {"event": "saw", "state": {"title": "Zażółć"}}
    assert window.wait(0.05) is None
    window.close()


def test_a_window_that_dies_is_told(start: Callable[[str], FlutterWindow]) -> None:
    window = start("raise SystemExit(3)")
    with pytest.raises(WindowDiedError, match="code 3"):
        window.wait(10)
    window.show({"title": "nobody sees it"})
    window.close()


def test_a_program_that_is_not_there() -> None:
    with pytest.raises(WindowDiedError, match="does not start"):
        FlutterWindow(["/nonexistent/window"])


def test_a_window_that_hangs_is_killed(
    start: Callable[[str], FlutterWindow], monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(flutter_window, "CLOSE_SECONDS", 0.1)
    window = start(
        'import time; print(\'{"event": "up"}\', flush=True); time.sleep(60)'
    )
    assert window.wait(10) == {"event": "up"}
    window.close()
    with pytest.raises(WindowDiedError):
        window.wait(10)

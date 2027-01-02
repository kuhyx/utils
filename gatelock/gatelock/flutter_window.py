# Copyright (c) 2027 Krzysztof Rudnicki
"""A window in Flutter for a lock whose rules are in Python.

The window is a program of its own (``gatelock_window`` has its parts). The two
talk in lines of JSON: what to show goes to its stdin, what the user did comes
from its stdout. The window closes when this program ends, however it ends. The
other end is ``gatelock_window/lib/src/brain.dart``.
"""

from __future__ import annotations

import contextlib
import json
import logging
import queue
import subprocess
import threading
from typing import TYPE_CHECKING, Any, Final

if TYPE_CHECKING:
    from collections.abc import Mapping, Sequence

_logger = logging.getLogger(__name__)

CLOSED: Final = "closed"
"""The last event of a window that ended in order."""
CLOSE_SECONDS: Final = 12.0
"""The window gives up its own teardown after 10 s."""


class WindowDiedError(RuntimeError):
    """The window is gone, and did not say that it closed."""


class FlutterWindow:
    """One running window."""

    def __init__(self, command: Sequence[str]) -> None:
        """Start ``command``.

        Raises:
            WindowDiedError: There is no such program.
        """
        try:
            self._program = subprocess.Popen(
                list(command), stdin=subprocess.PIPE, stdout=subprocess.PIPE
            )
        except OSError as exc:
            msg = f"the window does not start: {exc}"
            raise WindowDiedError(msg) from exc
        self._events: queue.SimpleQueue[dict[str, Any] | None] = queue.SimpleQueue()
        self._shown = ""
        threading.Thread(target=self._listen, daemon=True).start()

    @property
    def pid(self) -> int:
        """The process that owns the window."""
        return self._program.pid

    def _listen(self) -> None:
        for line in self._program.stdout or ():
            try:
                said = json.loads(line)
            except ValueError:
                said = None
            if isinstance(said, dict) and "event" in said:
                self._events.put(said)
            else:
                _logger.info("window: %s", line.decode(errors="replace").rstrip())
        self._events.put(None)

    def _write(self, said: Mapping[str, object]) -> None:
        pipe = self._program.stdin
        # A window that died is told by :meth:`wait`.
        with contextlib.suppress(OSError, ValueError):
            pipe.write(json.dumps(said).encode() + b"\n")
            pipe.flush()

    def show(self, state: Mapping[str, object]) -> None:
        """Show ``state``; nothing is sent when it is what is shown now."""
        text = json.dumps(state, sort_keys=True)
        if text != self._shown:
            self._shown = text
            self._write({"state": state})

    def wait(self, seconds: float) -> dict[str, Any] | None:
        """The next thing the user did; None when nothing came in ``seconds``.

        Raises:
            WindowDiedError: The window is gone without a word.
        """
        try:
            said = self._events.get(timeout=seconds)
        except queue.Empty:
            return None
        if said is None:
            code = self._program.wait()
            msg = f"the window ended by itself (code {code})"
            raise WindowDiedError(msg)
        return said

    def close(self) -> None:
        """Close the window and wait until the screen is given back."""
        self._write({"close": True})
        with contextlib.suppress(OSError, ValueError):
            self._program.stdin.close()
        try:
            self._program.wait(CLOSE_SECONDS)
        except subprocess.TimeoutExpired:
            _logger.exception("the window does not close")
            self._program.kill()
            self._program.wait()

# Copyright (c) 2026 Krzysztof Rudnicki
"""How long the X server itself answered nobody while a Tk loop stood frozen.

On 2026-12-27 nouveau held the X server in the kernel for minutes at a time.
Every request of every window waited, and the diet gate's loop stood 27 minutes
in ``Xlib.display.Display()``: the first reply of a new connection never came
(diet-guard-gate:c890f31a21). No app can draw or read a key then.

While the loop is late, ``ServerWatch`` asks the server for a connection of its
own. The time that request stays unanswered is the server's only when the server
is stuck in the kernel (or stopped) for it: a server that is busy with a request
(``setxkbmap``: 1-2 s for a new keymap) runs or sleeps, and the app that asked
is still the one to report.
"""

from __future__ import annotations

from contextlib import suppress
from pathlib import Path
import socket
import struct
import threading
import time
from typing import TYPE_CHECKING

from gatelock import _freeze

if TYPE_CHECKING:
    from collections.abc import Callable

__all__ = ["ServerWatch"]

#: A connection request with no credentials: byte order, version 11.0. The
#: server answers it with a welcome or a refusal, and either is an answer.
_HELLO = struct.pack("<cxHHHHxx", b"l", 11, 0, 0, 0)
#: States of ``/proc/<pid>/stat`` in which a process can not run at all: in the
#: kernel for a device (D), stopped (T) or held by a debugger (t).
_STUCK = frozenset("DTt")


def _state(pid: int | None) -> str:
    """Return the one-letter state of ``pid``, "" when it can not be read."""
    with suppress(OSError, IndexError):
        stat = Path(f"/proc/{pid}/stat").read_text(encoding="utf-8")
        return stat.rpartition(")")[2].split()[0]
    return ""


class ServerWatch:
    """Adds up the time in which the X server was stuck and answered nobody."""

    def __init__(
        self,
        display: str,
        patience: float,
        monotonic: Callable[[], float] = time.monotonic,
    ) -> None:
        """Watch the server of ``display`` once the loop is ``patience`` s late."""
        self._pid = _freeze.display_server(display)
        self._path = str(_freeze.socket_of(display))
        self._patience = patience
        self._monotonic = monotonic
        self._beat = monotonic()
        self._link: socket.socket | None = None
        self._sent = False
        self._asked = 0.0
        self._looks: list[bool] = []
        self._held = 0.0
        self._lock = threading.Lock()

    def look(self) -> None:
        """Ask the server when the loop is late, or see whether it has answered."""
        with self._lock:
            if self._pid is None or self._monotonic() - self._beat <= self._patience:
                return
            if self._link is not None:
                if not self._answered(self._link):
                    self._looks.append(_state(self._pid) in _STUCK)
                    return
                self._settle()
            self._ask()

    def beat(self) -> float:
        """Say the loop runs; return the seconds the server was stuck since."""
        with self._lock:
            self._beat = self._monotonic()
            self._settle()
            held, self._held = self._held, 0.0
            return held

    def _ask(self) -> None:
        self._link = socket.socket(socket.AF_UNIX)
        self._link.settimeout(0)
        self._sent, self._asked, self._looks = False, self._monotonic(), []
        if self._answered(self._link):  # no server there: nothing to ask
            self._settle()

    def _answered(self, link: socket.socket) -> bool:
        """Put the question, or see whether its answer came; a gone server is one."""
        try:
            if self._sent:
                link.recv(1)
                return True
            link.connect(self._path)
            link.send(_HELLO)
            self._sent = True
        except BlockingIOError:  # no answer yet, or no room yet in the queue
            return False
        except OSError:
            return True
        return False

    def _settle(self) -> None:
        """Close the question; count its time if the server was mostly stuck.

        An answer that was there at the first look counts nothing: the server
        is well.
        """
        if self._link is None:
            return
        self._link.close()
        self._link = None
        if self._looks and sum(self._looks) * 2 >= len(self._looks):
            self._held += self._monotonic() - self._asked

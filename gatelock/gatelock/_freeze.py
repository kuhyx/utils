# Copyright (c) 2026 Krzysztof Rudnicki
"""Why a Tk loop froze: where its thread stood, and how long the PC stood still.

On 2026-12-24 the diet gate's loop froze while the whole PC waited for memory
(diet-guard-gate:c890f31a21), and the report named no cause. ``StackWatch``
takes the frozen thread's stack while the freeze lasts. ``Pressure`` reads the
kernel's pressure totals (PSI): the time in which every running task of a group
waited for a CPU, for memory or for the disk. A freeze made of that time is the
PC's, not the app's.
"""

from __future__ import annotations

from contextlib import suppress
import os
from pathlib import Path
import re
import socket
import struct
import sys
import threading
import time
import traceback
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from collections.abc import Callable

__all__ = [
    "Pressure",
    "StackWatch",
    "display_server",
    "service_group",
    "socket_of",
    "terminal_of",
]

CGROUPS = Path("/sys/fs/cgroup")
SOCKETS = Path("/tmp/.X11-unix")  # noqa: S108 -- where X puts its sockets
RESOURCES = ("cpu", "memory", "io")
_FULL = re.compile(r"^full .*\btotal=(\d+)", re.MULTILINE)
_LOCAL_DISPLAY = re.compile(r"^(?:unix)?:(\d+)")
_CREDENTIALS = struct.Struct("3i")
#: Seconds between two looks of the stack watch.
_LOOK = 0.25
#: Where ``/proc/<pid>/stat`` names the terminal, counted after the command.
_TTY_FIELD = 4
#: The device numbers of the virtual terminals: major 4, minors 1 to 63.
_VT_MAJOR = 4
_VT_MINORS = range(1, 64)


def service_group(pid: int | str) -> Path | None:
    """Return the cgroup of ``pid`` when it is a service's own, else None.

    A shared group (a terminal's scope) counts other programs' waits too.
    """
    with suppress(OSError):
        name = Path(f"/proc/{pid}/cgroup").read_text(encoding="ascii").strip()
        if name.endswith(".service"):
            return CGROUPS / name.rpartition(":")[2].lstrip("/")
    return None


def socket_of(display: str) -> Path | None:
    """Return the socket of the X server of ``display``, None when it is not local."""
    match = _LOCAL_DISPLAY.match(display)
    return None if match is None else SOCKETS / f"X{match[1]}"


def display_server(display: str) -> int | None:
    """Return the pid of the X server behind ``display``, None when unknown."""
    path = socket_of(display)
    if path is None:
        return None
    with suppress(OSError), socket.socket(socket.AF_UNIX) as link:
        link.settimeout(0.2)
        link.connect(str(path))
        raw = link.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, _CREDENTIALS.size)
        return int(_CREDENTIALS.unpack(raw)[0]) or None
    return None


def terminal_of(pid: int | None) -> str:
    """Return the virtual terminal of ``pid`` (``tty7``), "" when it has none.

    An X server on the monitor sits on the terminal it draws to; Xvfb has none.
    """
    with suppress(OSError):
        stat = Path(f"/proc/{pid}/stat").read_text(encoding="utf-8")
        device = int(stat.rpartition(")")[2].split()[_TTY_FIELD])
        if os.major(device) == _VT_MAJOR and os.minor(device) in _VT_MINORS:
            return f"tty{os.minor(device)}"
    return ""


class Pressure:
    """How long the app's group and the X server's stood still, together."""

    def __init__(self, groups: list[Path]) -> None:
        """Watch ``groups``; none of them readable means nothing is known."""
        self._groups = groups
        self._last = self._read()

    def _read(self) -> list[list[int] | None]:
        return [self._totals(group) for group in self._groups]

    @staticmethod
    def _totals(group: Path) -> list[int] | None:
        try:
            texts = [
                (group / f"{name}.pressure").read_text(encoding="ascii")
                for name in RESOURCES
            ]
        except OSError:
            return None
        found = [_FULL.search(text) for text in texts]
        return [int(m[1]) if m else 0 for m in found]

    def since_last(self) -> float:
        """Return the seconds stood still since the last call; 0 when unknown.

        A page read back from swap counts as memory and as disk: the larger of
        the two is taken, not both.
        """
        before, self._last = self._last, self._read()
        stalled = 0
        for old, new in zip(before, self._last, strict=True):
            if old is not None and new is not None:
                cpu, memory, disk = (n - o for o, n in zip(old, new, strict=True))
                stalled += max(cpu, 0) + max(memory, disk, 0)
        return stalled / 1_000_000


class StackWatch:
    """A thread that takes the Tk thread's stack once per freeze."""

    def __init__(
        self,
        threshold: float,
        describe: Callable[[traceback.FrameSummary], str],
        monotonic: Callable[[], float] = time.monotonic,
    ) -> None:
        """Watch the thread that calls this; ``start`` begins the looks."""
        self._thread_id = threading.get_ident()
        self._threshold = threshold
        self._describe = describe
        self._monotonic = monotonic
        self._beat = monotonic()
        self._stack: list[str] = []
        self._over = threading.Event()
        self._looks: tuple[Callable[[], None], ...] = ()

    def start(self, *others: Callable[[], None]) -> None:
        """Look every quarter second until ``stop``; never keeps the app alive.

        ``others`` are looks of other watches, done on the same thread.
        """
        self._looks = (self.look, *others)
        threading.Thread(target=self._run, name="stall-stack", daemon=True).start()

    def stop(self) -> None:
        """End the looks: the window is gone."""
        self._over.set()

    def _run(self) -> None:
        while not self._over.wait(_LOOK):
            for look in self._looks:
                look()

    def look(self) -> None:
        """Take the stack when the loop is past the threshold and none is taken."""
        if self._stack or self._monotonic() - self._beat <= self._threshold:
            return
        frame = sys._current_frames().get(self._thread_id)  # noqa: SLF001
        if frame is not None:
            frames = traceback.extract_stack(frame)
            self._stack = [self._describe(f) for f in reversed(frames)]

    def beat(self) -> list[str]:
        """Say the loop runs; return the stack taken since the last beat."""
        self._beat = self._monotonic()
        taken, self._stack = self._stack, []
        return taken

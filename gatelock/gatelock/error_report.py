# Copyright (c) 2026 Krzysztof Rudnicki
"""Report every error and every wait over 1 s of a Tk (or any Python) app.

The Python reporter of kuhy's shared app-errors pipeline (utils
``DOCS-app-errors.md``; the Dart one is crdt_sync_flutter's, generalised from
kartka). ``install`` once at start-up hooks ``sys.excepthook``,
``threading.excepthook`` and Tk callback errors (``Misc._report_exception``,
which every root, ``GateRoot`` included, goes through), each chained to the
hook it replaces. ``Reporter.begin``/``wait`` time a user-visible wait, and
``watch_stalls`` reports a frozen Tk loop with no call-site work.

A report is one JSON line in ``$XDG_STATE_HOME/app-errors-spool/<app>.jsonl``
(``gatelock._error_spool``). The PC's ``app-errors`` ingest (utils
``app_errors/``) groups it by signature and hands it to the board, which files
a ticket. Reporting shows nothing on screen and never raises.
"""

from __future__ import annotations

from dataclasses import dataclass
import logging
import os
from pathlib import Path
import sys
import threading
import tkinter as tk
from typing import TYPE_CHECKING

from gatelock._error_spool import OVERLOAD_KIND, SLOW_KIND, Reporter, SlowWait
from gatelock._freeze import (
    Pressure,
    StackWatch,
    display_server,
    service_group,
    terminal_of,
)
from gatelock._server_watch import ServerWatch

if TYPE_CHECKING:
    from collections.abc import Callable
    from types import TracebackType

__all__ = [
    "SLOW_KIND",
    "STALL_TICK_MS",
    "Reporter",
    "SlowWait",
    "install",
    "watch_stalls",
]

#: How often the stall watch ticks, milliseconds.
STALL_TICK_MS = 100

#: A freeze is the X server's when it was stuck for this much of it. A server
#: that gets a request in now and then, between two long waits, answers some
#: questions at once, and those count nothing (12 stops of 0.75 s: 90 %).
SERVER_SHARE = 0.8

#: Names the virtual terminal on the monitor (``tty7``).
ACTIVE_VT = Path("/sys/class/tty/tty0/active")

_TK_DOOR = "_report_exception"

_logger = logging.getLogger(__name__)


@dataclass
class _Installed:
    """The process's reporter once ``install`` ran (tests put their own here)."""

    reporter: Reporter | None = None


INSTALLED = _Installed()


def _active_vt() -> str:
    """Return the virtual terminal on the monitor, "" where there is none."""
    try:
        return ACTIVE_VT.read_text(encoding="ascii").strip()
    except OSError, ValueError:
        return ""


def _server_vt() -> str:
    """Return the terminal this display is drawn on, "" when it has none."""
    return terminal_of(display_server(os.environ.get("DISPLAY", "")))


def _groups() -> list[Path]:
    """Return the groups whose stalls freeze the loop: this app's and X's."""
    server = display_server(os.environ.get("DISPLAY", ""))
    pids = ["self"] if server is None else ["self", str(server)]
    return [group for pid in pids if (group := service_group(pid)) is not None]


def watch_stalls(root: tk.Misc, reporter: Reporter) -> None:
    """Report each time ``root``'s event loop froze past the threshold.

    The operation is ``tk.mainloop``: a blocking call on the Tk thread.

    A freeze while the monitor showed another virtual terminal than the X
    server's goes to the log instead: the window is not on the monitor, so
    nobody waits for it, and X answers no window while the graphics driver is
    busy. On 2026-12-23 the night lockdown moved to tty1 and nouveau took
    32.7 s over it (diet-guard-gate:c890f31a21); on 2026-12-25 tty1 had been on
    the monitor for 16 h when nouveau held X for 85.9 s (book-guard:c890f31a21).
    A server that names no terminal (Xvfb) counts as on the one shown before.

    A freeze that would have been under the threshold had the PC not stood
    still (``gatelock._freeze``) is not the app's either: it counts in the
    board's one ticket of a PC that is too full. The same goes for the time in
    which the X server was stuck in the kernel and answered nobody
    (``gatelock._server_watch``): on 2026-12-27 nouveau held it for up to 27
    minutes at a time (diet-guard-gate:c890f31a21). A freeze that is the app's
    says where the Tk thread stood (``stack``) and how long the PC did
    (``pcStalledMs``).
    """
    # Lateness is monotonic: a wall-clock step (NTP at login) is not a freeze.
    last = [reporter.monotonic()]
    shown = [_active_vt()]
    home = _server_vt()
    pressure = Pressure(_groups())
    stacks = StackWatch(reporter.threshold, reporter.frame, reporter.monotonic)
    server = ServerWatch(
        os.environ.get("DISPLAY", ""), reporter.threshold / 4, reporter.monotonic
    )
    stacks.start(server.look)

    def tick() -> None:
        now = reporter.monotonic()
        late = round((now - last[0]) * 1000) - STALL_TICK_MS
        last[0] = now
        before, shown[0] = shown[0], _active_vt()
        frozen = late > reporter.threshold * 1000
        stack = stacks.beat()
        stalled = round(pressure.since_last() * 1000)
        held = round(server.beat() * 1000)
        own = home or before
        if frozen and before and shown[0] and {before, shown[0]} != {own}:
            _logger.warning(
                "the Tk loop froze for %d ms with its window off the monitor (%s"
                " before, %s after, the window on %s): nobody waited, not reported",
                late,
                before,
                shown[0],
                own,
            )
        elif frozen and (
            late - max(stalled, held) <= reporter.threshold * 1000
            or held >= late * SERVER_SHARE
        ):
            blame = f"{stalled} ms of it the PC stood still"
            if held > stalled:
                blame = f"{held} ms of it the X server was stuck and answered nobody"
            text = (
                f"the Tk loop froze for {late} ms, {blame};"
                f" it stood at {stack[0] if stack else '?'}"
            )
            _logger.warning("%s", text)
            reporter.report(OVERLOAD_KIND, text)
        elif frozen:
            stamp = int(reporter.clock() * 1000)
            cause: dict[str, object] = {"pcStalledMs": stalled}
            if stack:
                cause["stack"] = stack
            reporter.slow("tk.mainloop", late, wait_id=f"stall-{stamp:x}", cause=cause)
        try:
            root.after(STALL_TICK_MS, tick)
        except tk.TclError:  # the window is gone: the watch ends
            stacks.stop()

    root.after(STALL_TICK_MS, tick)


def install(
    app: str,
    repo: str,
    *,
    mark: str = "",
    build: int = 0,
    version: str | None = None,
) -> Reporter:
    """Hook uncaught, thread and Tk callback errors once; return the reporter.

    The spool is ``$XDG_STATE_HOME/app-errors-spool``; tests build a
    ``Reporter`` with their own ``spool`` instead.
    """
    # One set of process-wide hooks; a test pre-installs its own reporter by
    # setting INSTALLED.reporter, and no hook is touched.
    if INSTALLED.reporter is not None:
        return INSTALLED.reporter
    rep = Reporter(
        app=app,
        repo=repo,
        mark=mark,
        build=build,
        version=version,
    )
    prior_sys = sys.excepthook

    def sys_hook(
        kind: type[BaseException], value: BaseException, tb: TracebackType | None
    ) -> None:
        rep.report("uncaught.python", value, tb)
        prior_sys(kind, value, tb)

    prior_thread = threading.excepthook

    def thread_hook(args: threading.ExceptHookArgs) -> None:
        value: object = args.exc_value
        if value is None:
            value = args.exc_type.__name__
        rep.report("uncaught.thread", value, args.exc_traceback)
        prior_thread(args)

    # Misc._report_exception is the one door every Tk callback error passes,
    # whatever root subclass overrides report_callback_exception.
    prior_tk: Callable[[tk.Misc], None] = getattr(tk.Misc, _TK_DOOR)

    def tk_hook(widget: tk.Misc) -> None:
        _, value, tb = sys.exc_info()
        if value is not None:
            rep.report("uncaught.tk", value, tb)
        prior_tk(widget)

    sys.excepthook = sys_hook
    threading.excepthook = thread_hook
    setattr(tk.Misc, _TK_DOOR, tk_hook)
    INSTALLED.reporter = rep
    return rep

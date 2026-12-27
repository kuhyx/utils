# Copyright (c) 2026 Krzysztof Rudnicki
"""A Tk loop that waits for an X server stuck in the graphics driver."""

from __future__ import annotations

import os
import socket
from typing import TYPE_CHECKING
from unittest.mock import MagicMock

import pytest

from gatelock import _freeze, _server_watch, error_report
from gatelock._error_spool import Reporter
from gatelock.tests.errorkit import Clock, spool_lines

if TYPE_CHECKING:
    from collections.abc import Iterator
    from pathlib import Path


class Server:
    """An X server that answers a question only when told to."""

    def __init__(self, folder: Path) -> None:
        self.state = "D"
        self.door = socket.socket(socket.AF_UNIX)
        self.door.bind(str(folder / "X7"))
        self.door.listen(1)

    def answer(self) -> None:
        link = self.door.accept()[0]
        assert link.recv(12)[:4] == b"l\0\x0b\0"  # little-endian, version 11
        link.send(b"\0")
        link.close()


@pytest.fixture
def server(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> Iterator[Server]:
    monkeypatch.setattr(_freeze, "SOCKETS", tmp_path)
    monkeypatch.setenv("DISPLAY", ":7")
    found = Server(tmp_path)
    monkeypatch.setattr(_server_watch, "_state", lambda _: found.state)
    yield found
    found.door.close()


@pytest.fixture
def clock() -> Clock:
    return Clock()


@pytest.fixture
def watch(server: Server, clock: Clock) -> _server_watch.ServerWatch:
    made = _server_watch.ServerWatch(":7", 0.25, clock)
    server.door.accept()[0].close()  # it asked for the server's pid
    return made


def _looks(watch: _server_watch.ServerWatch, clock: Clock, count: int) -> None:
    for _ in range(count):
        clock.t += 0.25
        watch.look()


def test_the_time_of_a_stuck_server_counts(
    watch: _server_watch.ServerWatch, clock: Clock
) -> None:
    _looks(watch, clock, 12)  # asks at 0.5 s, still no answer at 3 s
    assert watch.beat() == 2.5
    assert watch.beat() == 0


def test_a_late_answer_counts_and_the_next_question_follows(
    server: Server, watch: _server_watch.ServerWatch, clock: Clock
) -> None:
    _looks(watch, clock, 6)
    server.answer()
    _looks(watch, clock, 5)  # answered 0.5 to 1.75 s; asked again, 1.75 to 2.75 s
    assert watch.beat() == 2.25


def test_a_well_server_counts_nothing(
    server: Server, watch: _server_watch.ServerWatch, clock: Clock
) -> None:
    _looks(watch, clock, 1)
    with pytest.raises(BlockingIOError):  # the loop is on time: no question
        _peek(server)
    for _ in range(4):
        _looks(watch, clock, 1)
        server.answer()
    assert watch.beat() == 0


def _peek(server: Server) -> None:
    server.door.settimeout(0)
    try:
        server.door.accept()
    finally:
        server.door.settimeout(None)


def test_a_server_busy_for_a_client_is_not_stuck(
    server: Server, watch: _server_watch.ServerWatch, clock: Clock
) -> None:
    server.state = "S"  # a new keymap: it waits for xkbcomp
    _looks(watch, clock, 12)
    assert watch.beat() == 0


def test_a_full_queue_is_no_answer(
    server: Server, watch: _server_watch.ServerWatch, clock: Clock
) -> None:
    waiting = []
    for _ in range(2):  # a queue of 1 holds two
        link = socket.socket(socket.AF_UNIX)
        link.connect(server.door.getsockname())
        waiting.append(link)
    _looks(watch, clock, 6)
    assert watch.beat() == 1.0
    for link in waiting:
        link.close()


def test_a_server_that_is_gone_ends_the_question(
    server: Server, watch: _server_watch.ServerWatch, clock: Clock
) -> None:
    _looks(watch, clock, 4)
    server.door.close()  # an end: the wait until now counts, no other follows
    _looks(watch, clock, 4)
    assert watch.beat() == 0.75


def test_no_local_server_is_never_asked(clock: Clock) -> None:
    watch = _server_watch.ServerWatch("far:0", 0.25, clock)
    _looks(watch, clock, 8)
    assert watch.beat() == 0


def test_state_of_a_process() -> None:
    assert _server_watch._state(os.getpid()) == "R"
    assert _server_watch._state(None) == ""


@pytest.mark.usefixtures("server")
@pytest.mark.parametrize(
    ("held", "kind"),
    [(9.2, "pc.overload"), (8.0, "pc.overload"), (7.9, "perf.slow")],
)
def test_a_freeze_of_the_server_is_not_the_apps(
    tmp_path: Path,
    clock: Clock,
    monkeypatch: pytest.MonkeyPatch,
    held: float,
    kind: str,
) -> None:
    # nouveau held the X server for up to 27 minutes at a time (2026-12-27).
    monkeypatch.setattr(_server_watch.ServerWatch, "beat", lambda _: held)
    monkeypatch.setattr(error_report, "_groups", list)
    rep = Reporter(app="tk-app", repo="r", spool=tmp_path, clock=clock, monotonic=clock)
    root = MagicMock()
    error_report.watch_stalls(root, rep)
    clock.t += 10.1
    root.after.call_args.args[1]()
    (entry,) = spool_lines(tmp_path, "tk-app")
    assert entry["kind"] == kind
    text = f"{held * 1000:.0f} ms of it the X server was stuck and answered nobody"
    assert (text in str(entry.get("error"))) == (kind == "pc.overload")

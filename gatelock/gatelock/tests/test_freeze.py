# Copyright (c) 2026 Krzysztof Rudnicki
"""Why a Tk loop froze: the PC's pressure totals and the frozen thread's stack."""

from __future__ import annotations

import os
import socket
import threading
import time
import tkinter as tk
from typing import TYPE_CHECKING
from unittest.mock import MagicMock

from gatelock import _freeze, error_report
from gatelock._error_spool import Reporter
from gatelock.tests.errorkit import Clock, spool_lines

if TYPE_CHECKING:
    from pathlib import Path
    import traceback

    import pytest


def _group(folder: Path, cpu: float, memory: float, disk: float) -> Path:
    folder.mkdir(exist_ok=True)
    for name, seconds in (("cpu", cpu), ("memory", memory), ("io", disk)):
        (folder / f"{name}.pressure").write_text(
            "some avg10=0.00 avg60=0.00 avg300=0.00 total=99000000\n"
            f"full avg10=0.00 avg60=0.00 avg300=0.00 total={round(seconds * 1e6)}\n"
        )
    return folder


def _name(frame: traceback.FrameSummary) -> str:
    return frame.name


def test_pressure_adds_cpu_to_the_larger_of_memory_and_disk(tmp_path: Path) -> None:
    app, server = _group(tmp_path / "app", 1, 1, 1), _group(tmp_path / "x", 0, 0, 0)
    pressure = _freeze.Pressure([app, server])
    _group(app, 1.5, 3, 2)
    _group(server, 0, 0, 1)
    assert pressure.since_last() == 3.5
    assert pressure.since_last() == 0


def test_pressure_is_zero_when_it_cannot_be_read(tmp_path: Path) -> None:
    pressure = _freeze.Pressure([tmp_path / "none"])
    _group(tmp_path / "none", 9, 9, 9)  # it appears: nothing to compare with
    assert pressure.since_last() == 0


def test_only_a_services_own_group_counts(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    file = tmp_path / "cgroup"
    monkeypatch.setattr(_freeze, "Path", lambda _: file)
    file.write_text("0::/user.slice/app.slice/diet-guard-gate.service\n")
    group = _freeze.CGROUPS / "user.slice/app.slice/diet-guard-gate.service"
    assert _freeze.service_group("self") == group
    file.write_text("0::/user.slice/tmux-spawn-1.scope\n")
    assert _freeze.service_group("self") is None
    file.unlink()
    assert _freeze.service_group("self") is None


def test_display_server_is_the_process_behind_the_socket(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(_freeze, "SOCKETS", tmp_path)
    with socket.socket(socket.AF_UNIX) as server:
        server.bind(str(tmp_path / "X7"))
        server.listen()
        assert _freeze.display_server(":7.0") == os.getpid()
    assert _freeze.display_server(":8") is None
    assert _freeze.display_server("far:0") is None


def test_terminal_of_names_a_virtual_terminal_only(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    stat = tmp_path / "stat"
    monkeypatch.setattr(_freeze, "Path", lambda _name: stat)
    seen = []
    # tty7, a terminal window's pts, a serial line, no terminal at all
    for device in (os.makedev(4, 7), os.makedev(136, 7), os.makedev(4, 64), 0):
        stat.write_text(f"9 (X (org) 1) S 1 9 9 {device} -1 0\n")
        seen.append(_freeze.terminal_of(9))
    stat.unlink()  # the process is gone
    assert [*seen, _freeze.terminal_of(9)] == ["tty7", "", "", "", ""]


def test_stack_watch_names_the_blocking_call_once() -> None:
    clock = Clock()
    watch = _freeze.StackWatch(1.0, _name, clock)
    watch.look()
    assert watch.beat() == []
    clock.t += 1.5
    looker = threading.Thread(target=watch.look)
    looker.start()
    looker.join()
    stack = watch.beat()
    assert "test_stack_watch_names_the_blocking_call_once" in stack
    assert watch.beat() == []


def test_stack_watch_thread_ends_with_the_window() -> None:
    watch = _freeze.StackWatch(0.0, _name)
    watch.start()
    time.sleep(0.4)
    watch.stop()
    assert "test_stack_watch_thread_ends_with_the_window" in watch.beat()


def test_a_freeze_of_the_pc_counts_as_overload_and_the_apps_own_as_slow(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, caplog: pytest.LogCaptureFixture
) -> None:
    group = _group(tmp_path / "app", 0, 0, 0)
    monkeypatch.setattr(error_report, "_groups", lambda: [group])
    clock = Clock()
    rep = Reporter(app="tk-app", repo="r", spool=tmp_path, clock=clock, monotonic=clock)
    root = MagicMock()
    error_report.watch_stalls(root, rep)
    tick = root.after.call_args.args[1]
    _group(group, 0.5, 5, 0)
    clock.t += 6.1
    tick()
    (full,) = spool_lines(tmp_path, "tk-app")
    assert full["kind"] == "pc.overload"
    assert "froze for 6000 ms, 5500 ms of it the PC stood still" in str(full["error"])
    assert str(full["error"]) in caplog.text
    _group(group, 0.5, 6, 0)  # 1 s of the next 6 s: the other 5 s are the app's
    clock.t += 6.1
    tick()
    entry = spool_lines(tmp_path, "tk-app")[1]
    assert entry["kind"] == "perf.slow"
    assert (entry["durationMs"], entry["pcStalledMs"]) == (6000, 1000)


def test_the_groups_are_the_apps_and_the_display_servers(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    groups = {"self": tmp_path / "app", "41": tmp_path / "x"}
    monkeypatch.setattr(error_report, "service_group", groups.get)
    monkeypatch.setattr(error_report, "display_server", {":0": 41, ":1": 42}.get)
    monkeypatch.setenv("DISPLAY", ":0")
    assert error_report._groups() == [tmp_path / "app", tmp_path / "x"]
    monkeypatch.setenv("DISPLAY", ":1")  # a server in a session's shared group
    assert error_report._groups() == [tmp_path / "app"]
    monkeypatch.delenv("DISPLAY")
    assert error_report._groups() == [tmp_path / "app"]


def test_the_stack_watch_stops_when_the_window_is_gone(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    stopped: list[bool] = []
    monkeypatch.setattr(_freeze.StackWatch, "stop", lambda _: stopped.append(True))
    root = MagicMock()
    error_report.watch_stalls(root, Reporter(app="tk-app", repo="r", spool=tmp_path))
    root.after.side_effect = tk.TclError
    root.after.call_args.args[1]()
    assert stopped == [True]

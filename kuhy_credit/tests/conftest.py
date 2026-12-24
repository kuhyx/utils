"""A real Tk root per test, always on a private Xvfb display.

The session starts its own Xvfb and points DISPLAY at it, so a plain
``pytest`` run never opens windows on the desktop it was started from.
"""

from __future__ import annotations

import os
import shutil
import subprocess
import tkinter as tk
from collections.abc import Iterator

import pytest

SERVERS: list[subprocess.Popen[bytes]] = []


@pytest.fixture(scope="session", autouse=True)
def private_display() -> Iterator[None]:
    xvfb = shutil.which("Xvfb")
    if xvfb is None:
        pytest.exit("Xvfb is required (the Tk tests never use the real display)", 2)
    read, write = os.pipe()
    # The kernel stops Xvfb when this process ends, not the fixture: with Python 3.15.3
    # Tk still talks to the display at exit, and with the server gone Xlib then exits
    # with code 1 after every test passed.
    keep = ["setpriv", "--pdeathsig", "TERM"]
    screen = ["-screen", "0", "1600x1200x24", "-nolisten", "tcp"]
    server = subprocess.Popen(
        [*keep, xvfb, "-displayfd", str(write), *screen],
        pass_fds=(write,),
        stderr=subprocess.DEVNULL,
    )
    SERVERS.append(server)  # a dropped Popen warns that its process still runs
    os.close(write)
    with os.fdopen(read) as fd:
        number = fd.readline().strip()
    old = os.environ.get("DISPLAY")
    os.environ["DISPLAY"] = f":{number}"
    yield
    if old is None:
        os.environ.pop("DISPLAY", None)
    else:
        os.environ["DISPLAY"] = old


@pytest.fixture
def root() -> Iterator[tk.Tk]:
    win = tk.Tk()
    win.geometry("480x320+0+0")
    yield win
    win.destroy()


class Opener:
    """Stands in for the browser launch: records URLs, opens nothing."""

    def __init__(self) -> None:
        self.urls: list[str] = []

    def __call__(self, url: str) -> None:
        self.urls.append(url)


@pytest.fixture
def opener() -> Opener:
    return Opener()

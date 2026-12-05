# Copyright (c) 2026 Krzysztof Rudnicki
"""The real ffmpeg runs the real command line: x11grab of an Xvfb window, stopped with SIGINT.

The argv tests in test_encoder.py cannot see an ffmpeg upgrade that rejects an option
(9.1 dropped -thread_queue_size as an input option: every x11grab part died at start).
Audio is the default sink's monitor, as in a real session. The frames -shortest holds back
and a SIGINT drops (10 s per part at ffmpeg's default) show here only now and then: on
the real display at 60 fps they always did, on Xvfb it depends on timing, so the last
assert is a floor, not the regression test for -shortest_buf_duration.
"""

import os
import shutil
import signal
import subprocess
import time
from typing import TYPE_CHECKING

import pytest

from game_recording import encoder

if TYPE_CHECKING:
    from collections.abc import Iterator
    from pathlib import Path

TOOLS = ("ffmpeg", "ffprobe", "Xvfb", "xwininfo", "pactl")
RECORD_S = 4.0


def _tool(name: str) -> str:
    return shutil.which(name) or name


def _have_pulse() -> bool:
    """A live pulse (PipeWire) server for the monitor source."""
    if any(shutil.which(tool) is None for tool in TOOLS):
        return False
    return not subprocess.run([_tool("pactl"), "info"], capture_output=True, check=False, timeout=10).returncode


pytestmark = pytest.mark.skipif(not _have_pulse(), reason=f"needs {', '.join(TOOLS)} and a pulse server")


@pytest.fixture
def display() -> Iterator[str]:
    """A private Xvfb; its display name."""
    read, write = os.pipe()
    xvfb = subprocess.Popen(
        [_tool("Xvfb"), "-displayfd", str(write), "-screen", "0", "320x240x24", "-nolisten", "tcp"],
        pass_fds=(write,), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )  # fmt: skip
    os.close(write)
    with os.fdopen(read) as pipe:
        number = pipe.readline().strip()
    try:
        yield f":{number}"
    finally:
        xvfb.terminate()
        xvfb.wait(timeout=10)


def _root_window(name: str) -> int:
    done = subprocess.run([_tool("xwininfo"), "-root", "-display", name], capture_output=True, text=True, check=True)
    return int(done.stdout.split("Window id:")[1].split()[0], 16)


def _last_video_stamp(video: Path) -> float:
    cmd = ["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "packet=pts_time", "-of", "csv=p=0"]
    done = subprocess.run([*cmd, str(video)], capture_output=True, text=True, check=True)
    return max(float(stamp) for stamp in done.stdout.split())


def test_a_stopped_part_keeps_its_frames_up_to_the_stop(display: str, tmp_path: Path) -> None:
    out = tmp_path / "part.mkv"
    t0 = time.time()
    spec = encoder.Spec(
        window_id=_root_window(display), fps=30, t0_unix=t0, out=str(out),
        audio="default", display=display, width=320, height=240,
    )  # fmt: skip
    with (tmp_path / "log").open("wb") as log:
        proc = subprocess.Popen(encoder.command(spec, encoder.X264), stdout=log, stderr=log)
        time.sleep(RECORD_S)
        assert proc.poll() is None, (tmp_path / "log").read_text(encoding="utf-8")
        stopped = time.time() - t0
        proc.send_signal(signal.SIGINT)
        proc.wait(timeout=30)
    # stamps are seconds on the t0 timeline; ffmpeg's start-up (slow on a busy machine) is not lost here
    assert _last_video_stamp(out) >= stopped - encoder.SHORTEST_BUF_S - 0.5

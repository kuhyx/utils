#!/usr/bin/python3
# Copyright (c) 2026 Krzysztof Rudnicki
"""A made-up game, its window and its recorders, for ``wrap_test.dart``.

The name that it is called by says which one it is. The folder ``$WORLD`` has
what they share: ``window`` (the size, nothing when hidden), ``state`` (a line
for each start and end of a recorder), ``t0`` and ``calls``.
"""

from __future__ import annotations

import json
import os
from pathlib import Path
import signal
import sys
import time

WORLD = Path(os.environ["WORLD"])
NAME, WORDS = Path(sys.argv[0]).name, sys.argv[1:]
STEP_S = 0.02
GSR_UNIX = 1_600_000_000


def add(name: str, line: str) -> None:
    """One more line in a file of the world."""
    with (WORLD / name).open("a") as file:
        file.write(line + "\n")


def read(name: str) -> str:
    """A file of the world; nothing when it is not there."""
    path = WORLD / name
    return path.read_text() if path.exists() else ""


def count(word: str) -> int:
    """How many recorders did `word`."""
    return read("state").split().count(word)


def telemetry(words: list[str]) -> None:
    """The game tells when its clock was what, and two moments."""
    told = {w.split("=", 1)[0]: w.split("=", 1)[1] for w in words if "=" in w}
    folder = Path(told["--feedback-dir"])
    folder.mkdir(parents=True, exist_ok=True)
    own = {"session": told["--session-id"]}
    rows = [
        {"event": "recording_sync", "ms": 100, "unix": float(read("t0")) + 0.5},
        {"event": "buy", "seq": 1, "ms": 1100, "buff": "armor", "cost": 7},
        {"event": "game_end", "seq": 2, "ms": 2100, "outcome": "won"},
    ]
    with (folder / "feedback.jsonl").open("a") as file:
        file.writelines(json.dumps(own | row) + "\n" for row in rows)


def game() -> int:
    """Does the steps of ``$PLAY`` and ends with the number of the last one."""
    (WORLD / "game.json").write_text(json.dumps([WORDS, os.environ.get("DEMO_X")]))
    (WORLD / "pid").write_text(str(os.getpid()))
    for step in json.loads(os.environ["PLAY"]):
        what, *rest = step.split()
        if what in {"start", "end"}:
            while count(what) < int(rest[0]):
                time.sleep(STEP_S)
        elif what == "window":
            (WORLD / "new").write_text(" ".join(rest))
            (WORLD / "new").replace(WORLD / "window")
        elif what == "sync":
            telemetry(WORDS)
        elif what == "sleep":
            time.sleep(float(rest[0]))
        elif what == "trap":
            for number in (signal.SIGTERM, signal.SIGHUP):
                signal.signal(number, lambda got, _: sys.exit(got + 40))
            add("state", "ready")
        elif what == "exit":
            return int(rest[0])
    signal.pause()
    return 0


def xdotool() -> int:
    """Knows the window of the game and nothing else."""
    size = read("window").split()
    if WORDS == ["search", "--onlyvisible", "--pid", read("pid")] and size:
        print("41\n77")  # noqa: T201
        return 0
    if WORDS[:2] == ["getwindowgeometry", "--shell"] and size:
        wide, high = size if WORDS[2] == "77" else ("10", "10")
        print(f"WINDOW={WORDS[2]}\nX=0\nY=0\nWIDTH={wide}\nHEIGHT={high}\nSCREEN=0")  # noqa: T201
        return 0
    return 1


def record(mode: str, out: Path) -> int:
    """Records until SIGINT; `mode` is how it fails."""
    own = os.getsid(0) == os.getpid()
    add("calls", f"nice {os.nice(0)}, own session {own}")
    print(f"{NAME} says hello")  # noqa: T201
    if mode == "broken":
        return 1
    done: list[int] = []
    signal.signal(signal.SIGINT, signal.SIG_IGN if mode == "deaf" else lambda *_: done.append(1))
    film = [{"format": {"start_time": "0.050000", "duration": "5.0"}}, {"packets": [{"pts_time": "5.0", "duration_time": "0.02"}]}]
    out.write_text("\n".join(["0.050000", *map(json.dumps, film)]) + "\n")
    if NAME == "ffmpeg":
        unix = -float(WORDS[WORDS.index("-output_ts_offset") + 1])
    else:
        unix = GSR_UNIX + 10 * count("start")
        Path(f"{out}.ts").write_text(f"monotonic\trealtime\n12\t{unix}000000\n")
    if not read("t0"):
        (WORLD / "t0").write_text(str(unix))
    add("state", "start")
    while not done and mode != "dies" and (NAME != "ffmpeg" or read("window")):
        time.sleep(STEP_S)
    if mode == "dies":
        time.sleep(0.2)
    add("state", "end")
    return 0


def copy() -> int:
    """ffprobe, and ffmpeg that only copies: a film is three lines of text."""
    asked = " ".join(WORDS)
    if NAME == "ffprobe":
        line = 0 if "csv=p=0" in asked else 1 if "format=" in asked else 2
        print(Path(WORDS[-1]).read_text().splitlines()[line])  # noqa: T201
    else:
        Path(WORDS[-1]).write_text(Path(WORDS[WORDS.index("-i") + 1]).read_text())
    return 0


def main() -> int:
    """Is the program that it is called."""
    if NAME in {"game", "xdotool"}:
        return game() if NAME == "game" else xdotool()
    add("calls", " ".join([NAME, *(f"<{word}>" for word in WORDS)]))
    if NAME == "gpu-screen-recorder":
        return record(os.environ.get("GSR", ""), Path(WORDS[-1]))
    if "x11grab" in WORDS:
        return record(os.environ.get("GRAB", ""), Path(WORDS[-1]))
    if WORDS[-1] == "-":
        return 0 if WORDS[WORDS.index("-c:v") + 1] in os.environ["ENCODERS"] else 1
    return copy()


sys.exit(main())

# Copyright (c) 2026 Krzysztof Rudnicki
"""The Python twin for ``twin_test.dart``: one call for each JSON line.

``[module, function, arguments]`` answers with the result or the words of the
error, ``["cli", words]`` with the exit code and what was printed, and
``["sound", effect]`` with the SHA-256 of the WAV file of that effect.
"""

from __future__ import annotations

import contextlib
import dataclasses
import hashlib
from importlib import import_module
import io
import json
from pathlib import Path
import sys
import tempfile

from music_theory import cli, sfx, wav
from music_theory.envelopes import Shape
from music_theory.sweep import Pitch
import numpy as np


def plain(value: object) -> object:
    """A result as JSON: a dataclass is the list of its fields."""
    if dataclasses.is_dataclass(value) and not isinstance(value, type):
        return [plain(getattr(value, f.name)) for f in dataclasses.fields(value)]
    if isinstance(value, np.ndarray):
        return value.tolist()
    if isinstance(value, list | tuple):
        return [plain(item) for item in value]
    return value


def frozen(value: object) -> object:
    """Patterns and degrees are tuples in Python, a signal is an array."""
    if isinstance(value, dict):
        return np.array(value["signal"], dtype=np.float64)
    return tuple(value) if isinstance(value, list) else value


def run(words: list[str]) -> list[object]:
    """One command line; a traceback is exit code 1."""
    out = io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(io.StringIO()):
        try:
            code = cli.main(words)
        except SystemExit as leave:
            code = leave.code
        except Exception:  # noqa: BLE001
            code = 1
    return [code, out.getvalue()]


def sound(effect: dict) -> str:
    """The checksum of an effect that Dart made up."""
    layers = []
    for layer in effect["layers"]:
        tone = layer["tone"]
        pitch = {**tone["pitch"], "hz": tuple(tone["pitch"]["hz"])}
        filtering = {**layer["filtering"], "hz": tuple(layer["filtering"]["hz"])}
        layers.append(
            sfx.Layer(
                sfx.Tone(tone["wave"], duty=tone["duty"], pitch=Pitch(**pitch)),
                Shape(**layer["shape"]),
                sfx.Filter(**filtering),
                sfx.Grit(**layer["grit"]),
                gain=layer["gain"],
                delay=layer["delay"],
            )
        )
    made = sfx.Sfx(**{**effect, "layers": tuple(layers)})
    with tempfile.TemporaryDirectory() as folder:
        path = wav.write(Path(folder) / "a.wav", sfx.render(made), made.sample_rate)
        return hashlib.sha256(path.read_bytes()).hexdigest()


def answer(request: list) -> object:
    """What one line asks for."""
    if request[0] == "cli":
        return run(request[1])
    if request[0] == "sound":
        return sound(request[1])
    module, function, arguments = request
    call = getattr(import_module(f"music_theory.{module}"), function)
    try:
        return plain(call(*map(frozen, arguments)))
    except ValueError as error:
        return {"error": str(error)}


for line in sys.stdin:
    print(json.dumps(answer(json.loads(line))), flush=True)

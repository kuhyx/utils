# Copyright (c) 2026 Krzysztof Rudnicki
"""The Python twin for ``twin_test.dart``.

With arguments it is the recorder of a made-up game. Without, it runs one call
for each JSON line of stdin and answers with one.
"""

from __future__ import annotations

import contextlib
import io
import json
import os
import sys

from game_recording import Config, MomentMap, cli, encoder, gsr, timeline
from game_recording.config import COMMON_DIRECT

CONFIG = Config(
    binaries_dir="data/demo_binaries",
    env_prefix="DEMO",
    moments=MomentMap(
        direct={
            **COMMON_DIRECT,
            "buy": ("buff", "bought", "cost"),
            "game_start": ("loadout", "cost", "men", "seed"),
            "command": ("order", "pos"),
        },
        passthrough_prefixes=("demo_", "milestone"),
    ),
    extra_blocking_flags=("DEMO_BOT",),
)


def commands(call: dict) -> list[list[str]]:
    """Every command line that the recorder makes for one part."""
    spec = encoder.Spec(**call["spec"])
    return [
        encoder.command(spec, encoder.NVENC),
        encoder.command(spec, encoder.X264),
        gsr.command(spec),
        gsr.shift_command("a b.mkv", "c.mkv", call["shift"]),
        [timeline.escape_meta(call["text"]), str(gsr.parse_first_frame(call["text"]))],
    ]


def run(call: dict) -> list[object]:
    """One command line: exit code, stdout, stderr."""
    os.environ.clear()
    os.environ.update(call["env"])
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        try:
            code = cli.main(call["argv"], CONFIG)
        except SystemExit as done:
            code = done.code
            if isinstance(code, str):
                err.write(code + "\n")
                code = 1
        except Exception as crash:  # noqa: BLE001 -- a traceback is exit 1
            code = f"crash {type(crash).__name__}: {crash}"
    return [code, out.getvalue(), err.getvalue()]


if len(sys.argv) > 1:
    sys.exit(cli.main(sys.argv[1:], CONFIG))
for line in sys.stdin:
    asked = json.loads(line)
    print(json.dumps(commands(asked) if "spec" in asked else run(asked)), flush=True)  # noqa: T201

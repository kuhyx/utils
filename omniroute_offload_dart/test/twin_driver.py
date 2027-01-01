# Copyright (c) 2026 Krzysztof Rudnicki
"""Runs Python ``omniroute_offload`` for ``twin_test.dart``: a JSON line in, one out."""

from __future__ import annotations

import contextlib
from datetime import datetime
import io
import itertools
import json
import os
from pathlib import Path
import sys
import time
from types import SimpleNamespace
from typing import Any, Self

from omniroute_offload import _cli, _hook, _privacy, gateway
from omniroute_offload import _gw_combo as combo
from omniroute_offload import _gw_docker as dock
from omniroute_offload import _gw_health as health
from omniroute_offload import _gw_update as update

lines = iter(sys.stdin.readline, "")


class Piped(io.StringIO):
    """What comes in on stdin."""


class Fixed(datetime):
    """A clock that stands still."""

    at = 0.0

    @classmethod
    def now(cls, tz: Any = None) -> Self:
        """Return the time of the round."""
        return cls.fromtimestamp(cls.at, tz)


for module in (combo, health, update):
    module.datetime = Fixed
ticks = itertools.count(step=1000)
health.time = SimpleNamespace(monotonic=lambda: next(ticks), sleep=lambda _: None)
dock.time = SimpleNamespace(
    strftime=lambda form: time.strftime(form, time.localtime(Fixed.at))
)


def _chunks(call: dict[str, Any]) -> int:
    print(json.dumps(_cli.split_chunks(call["text"], call["size"])))
    return 0


MAINS = {
    "gateway": lambda call: gateway.main(call["args"]),
    "ask": lambda call: _cli.main(call["args"]),
    "hook": lambda _: _hook.main(),
    "dir": lambda call: _privacy.check_dir_main(call["args"]),
    "chunks": _chunks,
}

for line in lines:
    call = json.loads(line)
    os.environ.update(call["env"])
    home = Path(call["env"]["HOME"])
    Fixed.at = call["at"]
    update.HUB = call["hub"]
    _privacy.CACHE = home / ".cache/omniroute_offload/visibility.json"
    _privacy.SCRATCH_ROOTS = tuple(Path(x) for x in call["scratch"])
    _cli.KEY_FILE = home / ".config/omniroute/api_key"
    _cli.ENDPOINT = call["server"] + "/v1/chat/completions"
    sys.stdin = Piped(call.get("stdin", ""), None)
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        try:
            code: Any = MAINS[call["op"]](call)
        except SystemExit as stop:
            code = stop.code
        except Exception as error:  # noqa: BLE001 -- a crash is an answer too
            code = f"crash {error!r}"
    print(json.dumps([code, out.getvalue(), err.getvalue()]), flush=True)  # noqa: T201 -- the answer

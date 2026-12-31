# Copyright (c) 2026 Krzysztof Rudnicki
"""Runs the Python ``freedays`` command for ``twin_test.dart``."""

from __future__ import annotations

import contextlib
import io
import json
import logging
from pathlib import Path
import sys

from freedays import _cli, _hmac
from freedays._paths import Paths as FreePaths
from sickdays._paths import Paths as SickPaths

logging.disable(logging.CRITICAL)


def answer(ask: dict) -> list[object]:
    """The exit code and the two outputs of one command."""
    home = Path(ask["home"])
    FreePaths.default = classmethod(lambda _: FreePaths.under(home / "free"))
    SickPaths.default = classmethod(lambda _: SickPaths.under(home / "sick"))
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        try:
            code = _cli.main(ask["argv"])
        except SystemExit as exc:
            code = exc.code
    trail = home / "free" / "audit.jsonl"
    lines = trail.read_text().splitlines() if trail.exists() else []
    key = home / "free" / "hmac.key"
    genuine = [_hmac.verify(json.loads(line), key_file=key) for line in lines]
    return [code, out.getvalue(), err.getvalue(), genuine]


for request in sys.stdin:
    print(json.dumps(answer(json.loads(request))), flush=True)

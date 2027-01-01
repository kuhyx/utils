# Copyright (c) 2026 Krzysztof Rudnicki
"""Runs Python ``flutter_web_drive`` for ``twin_test.dart``: a JSON line in, one out."""

from __future__ import annotations

import contextlib
import io
import json
import os
import sys

from flutter_web_drive import cli, semantics

for line in sys.stdin:
    call = json.loads(line)
    if "js" in call:
        print(json.dumps({name: getattr(semantics, name) for name in call["js"]}), flush=True)  # noqa: T201
        continue
    os.environ.update(call["env"])
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        try:
            code = cli.main(call["argv"], stdin=io.StringIO(call["stdin"]))
        except SystemExit as done:
            code = done.code
        except Exception as crash:  # noqa: BLE001 -- a traceback is exit 1
            code = f"crash {type(crash).__name__}"
    print(json.dumps([code, out.getvalue(), err.getvalue()]), flush=True)  # noqa: T201

# Copyright (c) 2026 Krzysztof Rudnicki
"""Runs the Python HTTP bridge for ``twin_test.dart``."""

from __future__ import annotations

import asyncio
import contextlib
import io
import json
import logging
import sys
from typing import Any

from rtdb_relay.http_bridge import Bridge, Target, parse
from rtdb_relay.server import RequestError

logging.disable(logging.CRITICAL)


def options(argv: list[str]) -> dict[str, Any]:
    """What the command line means, or that it is refused."""
    with contextlib.redirect_stderr(io.StringIO()):
        try:
            app, root, target = parse(argv)
        except (SystemExit, ValueError):
            return {"refused": True}
    return {
        "app": app,
        "root": root,
        "base": target.base,
        "prefix": target.prefix,
        "headers": target.headers,
        "start": list(target.start),
    }


async def answer(ask: dict[str, Any]) -> dict[str, Any]:
    """The answer to one request of the phone."""
    if "argv" in ask:
        return options(ask["argv"])
    target = Target(ask["base"], ask["prefix"], ask["headers"])
    bridge = Bridge(target, now=lambda: ask["now"] / 1000)
    try:
        return await bridge.handle(ask["body"])
    except RequestError as err:
        return {"code": err.code, "error": str(err), "retry": err.retry}
    finally:
        await bridge._http.aclose()


for request in sys.stdin:
    print(json.dumps(asyncio.run(answer(json.loads(request)))), flush=True)

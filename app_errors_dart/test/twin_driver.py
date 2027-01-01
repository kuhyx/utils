# Copyright (c) 2026 Krzysztof Rudnicki
"""Runs the Python ``app_errors`` for ``twin_test.dart``: a JSON line in, one out."""

from __future__ import annotations

import json
from pathlib import Path
import sys
from typing import Any

from app_errors import ingest, origin, store
from app_errors.rtdb import RestRtdb
from app_errors.signature import signature


def _paths(root: Path, sources: str) -> ingest.Paths:
    return ingest.Paths(
        state=root / "ingest" / "state.json",
        reports=root / "reports",
        spool=root / "spool",
        src_root=Path(sources),
    )


def _ingest(args: dict[str, Any]) -> list[Any]:
    db = RestRtdb(args["url"], lambda: "tok") if args["url"] else None
    done = ingest.run(
        _paths(Path(args["root"]), args["sources"]), db, keep=args["keep"]
    )
    return [done.merged, done.rtdb_error]


def _resolve(args: dict[str, Any]) -> bool:
    paths = _paths(Path(args["root"]), args["sources"])
    state = store.load(paths.state)
    if not store.resolve(state, args["app"], args["signature"], now=args["now"]):
        return False
    store.save(paths.state, state)
    store.write_reports(paths.reports, state)
    return True


def _signature(args: dict[str, Any]) -> list[str]:
    found = signature(args["entry"], app=args["app"])
    return [found.id, found.type, found.message, found.where]


OPS = {
    "ingest": _ingest,
    "resolve": _resolve,
    "signature": _signature,
    "slug": lambda args: origin.slug_from_url(args["url"]),
}

for line in sys.stdin:
    call = json.loads(line)
    print(json.dumps(OPS[call["op"]](call)), flush=True)  # noqa: T201 -- the answer

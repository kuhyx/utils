# Copyright (c) 2026 Krzysztof Rudnicki
"""Runs Python ``feedback_inbox`` for ``twin_test.dart``: a JSON line in, one out."""

from __future__ import annotations

import json
from pathlib import Path
import sys
import time
from typing import Any

from feedback_inbox import _inbox, _origin, _todo, _units


def _take(args: dict[str, Any]) -> list[Any]:
    root = Path(args["root"])
    importer = _inbox.Importer(
        _todo.McpTodoClient(args["url"], root / "token"),
        "kuhyx",
        Path(args["sources"]),
    )
    results = _inbox.run_once(root / "data", importer, time.time())
    return [[x.bundle.name, x.outcome, x.task_id, x.detail] for x in results]


def _sync(args: dict[str, Any]) -> list[Any]:
    root = Path(args["root"])
    calls: list[list[str]] = []

    def systemctl(arguments: Any) -> int:
        calls.append(list(arguments))
        return 0

    return [_units.sync_units(root / "data", root / "units", systemctl), calls]


def _said(args: dict[str, Any]) -> list[Any]:
    try:
        return [True, _todo._tool_text(args["body"])]  # noqa: SLF001 -- the twin
    except _todo.TodoError as error:
        return [False, str(error)]


OPS = {
    "take": _take,
    "sync": _sync,
    "said": _said,
    "slug": lambda args: _origin.slug_from_url(args["url"]),
}

for line in sys.stdin:
    call = json.loads(line)
    print(json.dumps(OPS[call["op"]](call)), flush=True)  # noqa: T201 -- the answer

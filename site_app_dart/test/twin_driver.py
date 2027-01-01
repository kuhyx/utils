# Copyright (c) 2026 Krzysztof Rudnicki
"""Runs Python ``site_app`` for ``twin_test.dart``: a JSON line in, one out."""

from __future__ import annotations

import contextlib
import json
from pathlib import Path
import sys
from typing import Any

from repo_contract.site_app import Android, SiteApp
from site_app import android, one_response, publish, reuse, scan


def _app(args: dict[str, Any]) -> SiteApp:
    return SiteApp(
        args["name"],
        "T",
        "S",
        "tool",
        args.get("build", "true"),
        "dist",
        allow=tuple(args.get("allow", ())),
        android=Android(args["label"], "icon") if "label" in args else None,
    )


def _stage(args: dict[str, Any]) -> list[Any]:
    """Stage and fold; the folder itself is compared by the caller."""
    try:
        root = publish.stage(Path(args["dist"]), _app(args), Path(args["into"]))
    except publish.Refused as error:
        return [False, str(error)]
    return [True, one_response.fold(root, args["name"])]


def _pack(args: dict[str, Any]) -> list[Any]:
    """What goes into an APK, without the tools of the SDK."""
    root = Path(args["root"])
    try:
        android.lay_out(root, _app(args), root.parent / "shared", Path(args["into"]))
    except android.Failed as error:
        return [False, str(error)]
    return [True, android.digest(Path(args["repo"]), _app(args), root)]


OPS = {
    "stage": _stage,
    "pack": _pack,
    "scan": lambda args: [str(hit) for hit in scan.scan_tree(Path(args["root"]))],
    "key": lambda args: reuse.key(Path(args["repo"]), _app(args)),
}

for line in sys.stdin:
    call = json.loads(line)
    with contextlib.redirect_stdout(sys.stderr):  # it tells what it leaves out
        answer = json.dumps(OPS[call["op"]](call))
    print(answer, flush=True)  # noqa: T201 -- the answer

# Copyright (c) 2026 Krzysztof Rudnicki
"""Runs the Python ``focus_project`` for ``twin_test.dart``."""

from __future__ import annotations

from datetime import date, datetime
import json
import logging
from pathlib import Path
import sys
from typing import Any

import focus_project as fp
from focus_project import _api, _clock, carry, harvest, ledger

if "-v" not in sys.argv:
    logging.disable(logging.CRITICAL)


def _day(text: str | None) -> date | None:
    return None if text is None else date.fromisoformat(text)


def _days(args: dict[str, Any]) -> dict[str, Any]:
    """The arguments with their days and times read."""
    done = dict(args)
    for key in ("start", "end"):
        if key in done:
            done[key] = _day(done[key])
    if done.get("test_at"):
        done["test_at"] = datetime.fromisoformat(done["test_at"])
    if "trips" in done:
        done["trips"] = [fp.Trip.from_dict(row) for row in done["trips"]]
    if "weekend_answers" in done:
        done["weekend_answers"] = {
            date.fromisoformat(day): said
            for day, said in done["weekend_answers"].items()
        }
    return done


def _balance(day: str) -> list[int]:
    found = carry.balance(date.fromisoformat(day))
    return [found.own, found.carried_in, found.carry_out]


def _update(args: dict[str, Any]) -> list[Any]:
    done = fp.apply_update(
        args["id"], today=_day(args["today"]), **_days(args["changes"])
    )
    return [done.project.to_dict(), done.effective_from.isoformat()]


def _evidence(args: dict[str, Any]) -> list[Any]:
    file = args.get("file")
    row = fp.record_evidence(
        args["id"],
        args["milestone"],
        args["kind"],
        args.get("value"),
        file=Path(file) if file else None,
    )
    return [row.ms, row.milestone, row.kind, row.value]


def _milestones(_: dict[str, Any]) -> list[Any]:
    now = datetime.fromtimestamp(_clock.now())
    return [[m.to_dict() for m in fp.milestones(p, now)] for p in fp.list_projects()]


def _owed(_: dict[str, Any]) -> Any:
    found = fp.owed_lock(datetime.fromtimestamp(_clock.now()))
    return found and found.to_dict()


def _active(args: dict[str, Any]) -> str | None:
    found = fp.active(date.fromisoformat(args["day"]))
    return found.id if found else None


OPS = {
    "create": lambda a: fp.create_project(a["id"], **_days(a["fields"])).to_dict(),
    "end": lambda a: fp.end_project(a["id"], _day(a["day"])).to_dict(),
    "update": _update,
    "trip": lambda a: fp.add_trip(a["id"], _day(a["start"]), _day(a["end"])).to_dict(),
    "weekend": lambda a: fp.answer_weekend(
        a["id"], _day(a["day"]), trip=a["trip"]
    ).to_dict(),
    "evidence": _evidence,
    "checks": lambda a: fp.run_checks(a["id"]),
    "milestones": _milestones,
    "owed": _owed,
    "active": _active,
    "down": lambda a: fp.stands_down(a["gate"], _day(a["day"])),
    "status": lambda a: fp.status(_day(a["day"])),
    "balance": lambda a: _balance(a["day"]),
    "minutes": lambda a: fp.minutes_for(_day(a["day"])),
    "unbacked": lambda a: fp.unbacked_minutes_for(_day(a["day"])),
    "record": lambda a: fp.record_activity(**a),
    "harvest": lambda _: harvest.harvest() == 0,
}


def answer(ask: dict[str, Any]) -> dict[str, Any]:
    """What one call returns or raises."""
    _clock.now = lambda: ask["now"]
    _api.time.time_ns = lambda: round(ask["now"] * 1000) * 1_000_000
    try:
        return {"ok": OPS[ask["op"]](ask["args"])}
    except KeyError as exc:
        return {"unknown": exc.args[0]}
    except fp.RegistryError:
        return {"registry": True}
    except ledger.LedgerError:
        return {"ledger": True}
    except ValueError as exc:
        text = str(exc)
        if text.startswith("Invalid isoformat string"):
            text = "slot must be a naive local ISO datetime"
        return {"refused": text}


for request in sys.stdin:
    print(json.dumps(answer(json.loads(request))), flush=True)

# Copyright (c) 2026 Krzysztof Rudnicki
"""Answers the questions of ``twin_test.dart`` with the Python ``earned_time``."""

from __future__ import annotations

import contextlib
from datetime import date, datetime, timedelta
import io
import itertools
import json
import logging
from pathlib import Path
import sys
from types import SimpleNamespace

import earned_time as et
from earned_time import _cli, _cs2_lock, _leisure, _seven

logging.disable(logging.CRITICAL)


def project(on: bool) -> object:
    found = SimpleNamespace(
        start=date(2026, 11, 1), daily_minutes=120, replaces=("book", "leetcode")
    )
    return SimpleNamespace(
        active=lambda day: found if on and day >= found.start else None
    )


def iso(day: date | None) -> str | None:
    return None if day is None else day.isoformat()


def show(res: et.Resolution) -> list[object]:
    return [
        [res.base.gaming_minutes, res.base.shutdown_minutes],
        [
            [t.earner.name, t.answer, t.gaming_minutes, t.shutdown_minutes]
            for t in res.terms
        ],
        res.gaming_minutes,
        res.shutdown_minutes,
        res.sick,
        res.sick_lift_minutes,
        res.gaming_enforced,
    ]


def grid(ask: dict) -> list[object]:
    day = date.fromisoformat(ask["day"])
    registry = {
        "legacy": et.EARNERS,
        "tutor": et.TUTOR_EARNERS,
        "default": et.earners_for(day),
    }[ask["mode"]]
    options = [(None, 1, 2, 60) if e.kind == "counted" else (0, 1) for e in registry]
    out = []
    for values in itertools.product(*options):
        answers = dict(zip([e.name for e in registry], values, strict=True))
        for sick, leisure in ((False, None), (True, None), (False, True)):
            res = et.resolve(answers, day, registry, sick=sick, leisure=leisure)
            out.append(show(res))
    return out


def verdict(v: et.Maturity) -> list[object]:
    return [
        v.name,
        str(v.level),
        list(v.reasons),
        v.credit_days,
        v.credit_rows,
        iso(v.first_credit),
        iso(v.last_credit),
        iso(v.confirmed_on),
        iso(v.penalty_from),
        iso(v.penalty_start),
        v.checked,
    ]


def of_earner(
    item: et.Earner, ledger: Path, key: Path, day: date, now: datetime
) -> list[object]:
    out: list[object] = [item.name]
    for off in (False, True):
        fact = et.read_progress(item, ledger, key, day, gate_off=off)
        out += [
            et.done_today(item, ledger, key, now=now, gate_off=off),
            et.credit_units(item, ledger, key, day, gate_off=off),
            et.first_credit_at(item, ledger, key, day, gate_off=off),
            fact and [fact.done, fact.target],
        ]
    minutes = et.daily_minutes(item, ledger, key, day - timedelta(days=9), day)
    out.append(minutes and {str(d): n for d, n in sorted(minutes.items())})
    out.append(verdict(et.maturity(item, ledger, key, day)))
    return out


def ledgers(ask: dict) -> list[object]:
    home, key = Path(ask["home"]), Path(ask["key"])
    day = date.fromisoformat(ask["day"])
    now = datetime.fromtimestamp(ask["now"]).astimezone()
    registered = et.earners_for(day)
    items = dict.fromkeys((*et.all_earners(), *registered))
    rows = [of_earner(e, home / e.ledger, key, day, now) for e in items]
    answers = {
        e.name: et.credit_units(e, home / e.ledger, key, day) for e in registered
    }
    firsts = {
        e.name: et.maturity(e, home / e.ledger, key, day).first_credit
        for e in registered
    }
    progress = et.progress_map(day, home, key, gate_off=ask["off"])
    res = et.resolve(
        answers, day, first_credits=firsts, sick=ask["sick"], progress=progress
    )
    _cli.home, _cli.KEY_FILE = (lambda: home), key
    # Its default path is bound at import: the stand-in must be passed.
    first_leisure = et.leisure_from(Path(ask["leisure"]))
    texts = []
    for flags in ([], ["--json"]):
        with contextlib.redirect_stdout(io.StringIO()) as text:
            _cli.main(["maturity", "--day", ask["day"], *flags])
        texts.append(text.getvalue())
    return [
        rows,
        {name: [p.done, p.target] for name, p in progress.items()},
        show(res),
        [et.earlier_by(day), et.shutdown_ceiling_for(day), iso(first_leisure)],
        texts,
    ]


for line in sys.stdin:
    asked = json.loads(line)
    sys.modules["focus_project"] = project(asked["focus"])
    _leisure.LEISURE_FROM_PATH = Path(asked["leisure"])
    _seven.SEVEN_FROM_PATH = Path(asked["seven"])
    lock = asked["lock"] and _cs2_lock.LockDay(*asked["lock"])
    _cs2_lock.lock_day = lambda _day, found=lock: found
    answer = grid(asked) if "mode" in asked else ledgers(asked)
    sys.stdout.write(json.dumps(answer) + "\n")

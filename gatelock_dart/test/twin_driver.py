# Copyright (c) 2026 Krzysztof Rudnicki
"""Runs the Python gatelock logic for ``twin_test.dart``."""

from __future__ import annotations

from datetime import UTC, datetime
import json
import logging
from pathlib import Path
import sys
from unittest.mock import MagicMock

from gatelock import log_integrity
from gatelock._agent_proof import ProcTable, honoured
from gatelock._arbiter import Arbiter
from gatelock._claimfile import held_grabs
from gatelock._claims import Claim
from gatelock._error_spool import Reporter
from gatelock._escape import EscapeDraft, EscapePolicy, EscapeTracker
from gatelock._evening_state import Sources, cutoff_for, evaluate
from gatelock._queue import stronger_claims
from gatelock._stepback import StepBack
from gatelock.log_integrity import compute_entry_hmac, verify_entry_hmac
from gatelock.morning_session import morning_skip
from gatelock.night_lockdown import evening_lockdown_today

logging.disable(logging.CRITICAL)

arbiters: dict[str, Arbiter] = {}
steppers: dict[str, StepBack] = {}


def when(ask: dict) -> datetime:
    """The time of a call."""
    return datetime.fromtimestamp(ask["now"], tz=UTC)


def night(ask: dict) -> object:
    """The evening lockdown of today."""
    locked = evening_lockdown_today(Path(ask["path"]), when(ask))
    return None if locked is None else int(locked.timestamp())


def morning(ask: dict) -> object:
    """The skip of today."""
    log_integrity.DEFAULT_HMAC_KEY_FILE = Path(ask["key"])
    skip = morning_skip(Path(ask["path"]), when(ask), wait=False)
    return skip and [skip.outcome, skip.exempt_until.timestamp()]


def parse(ask: dict) -> object:
    """The claim in a text, written again."""
    claim = Claim.from_json(ask["text"])
    return claim and claim.to_json()


def proof(ask: dict) -> object:
    """The claims that count, by a made-up process table."""
    claims = [Claim.from_json(text) for text in ask["claims"]]
    procs = ProcTable(root=Path(ask["root"]), claude_dir=Path(ask["claude"]), ticks=100)
    return [c.instance_id for c in honoured(claims, procs=procs, now=ask["now"])]


def evening(ask: dict) -> object:
    """What an evening still asks for, and its cutoff in minutes."""
    home = Path(ask["path"])
    sources = Sources(
        home,
        home / "key",
        home / "free/free_days.json",
        home / "sick/sick_days.json",
    )
    found = evaluate(when(ask), sources)
    cutoff = cutoff_for(when(ask).astimezone().date())
    return [
        found.stood_down,
        list(found.todo),
        list(found.unchecked),
        cutoff.hour * 60 + cutoff.minute,
    ]


def make(ask: dict) -> object:
    """A new arbiter that publishes."""
    arbiter = Arbiter(
        ask["app"],
        ask["rank"],
        grab=ask["grab"],
        disable_vt=ask["vt"],
        runtime_dir=Path(ask["path"]),
    )
    arbiter.publish()
    arbiters[arbiter.claim.instance_id] = arbiter
    return arbiter.claim.instance_id


def verdict(ask: dict) -> object:
    """What one arbiter may do."""
    found = arbiters[ask["id"]].evaluate()
    return [found.reason, found.blocked_by and found.blocked_by.instance_id]


def holder(ask: dict) -> object:
    """Who has the screen."""
    found = arbiters[ask["id"]].describe_holder()
    return found and found.to_json()


def held(ask: dict) -> object:
    """Every claim with a held grab."""
    return [c.instance_id for c in held_grabs(Path(ask["path"]) / "claims")]


def step_back(ask: dict) -> object:
    """Whether a lock with no real window is hidden after one more look."""
    if ask["id"] not in steppers:
        steppers[ask["id"]] = StepBack(
            MagicMock(), MagicMock(), arbiters[ask["id"]], lambda: None
        )
    steppers[ask["id"]]._tick()  # noqa: SLF001
    return steppers[ask["id"]].suspended


def escape(ask: dict) -> object:
    """All that a history says, before and after one more use."""
    path = Path(ask["path"])
    tracker = EscapeTracker(
        EscapePolicy(**ask["policy"]), path, key_file=Path(ask["key"])
    )
    tracker.load()

    def budget() -> list:
        return [
            tracker.is_budget_exhausted(today=ask["today"]),
            tracker.compute_lockout_seconds(today=ask["today"]),
            tracker.budget_summary(today=ask["today"]),
            tracker.format_recent(),
        ]

    before = budget()
    draft = EscapeDraft(**ask["draft"])
    wrong = tracker.validate(draft)
    if wrong is None:
        tracker.record(draft, today=ask["today"])
    text = path.read_text(encoding="utf-8") if path.exists() else None
    return [tracker.tampered, before, wrong, budget(), text]


def spool(ask: dict) -> object:
    """The reports that the Dart test writes too."""
    reporter = Reporter(
        app="leetcode-guard",
        repo="kuhyx/leetcode-guard",
        spool=Path(ask["path"]),
        build=5,
        version=ask["version"],
        clock=lambda: ask["now"],
    )
    reporter.report("uncaught", 'źle "12"\n\U0001f600')
    reporter.slow("coach.load", 2000, wait_id="a-1", route="coach")
    reporter.slow("x", 1500, wait_id="a-2", route="", still=True)
    reporter.slow("y", 9, wait_id="b", cause={"pcStalledMs": 7, "route": "z"})
    return None


def spam(ask: dict) -> object:
    """Many reports, while Dart writes to the same file."""
    for i in range(ask["count"]):
        Reporter(app="leetcode-guard", repo="r", spool=Path(ask["path"])).report(
            "python", f"e{i}"
        )
    return None


CALLS = {
    "spool": spool,
    "spam": spam,
    "sign": lambda a: compute_entry_hmac(a["entry"], key_file=Path(a["path"])),
    "verify": lambda a: verify_entry_hmac(a["entry"], key_file=Path(a["path"])),
    "night": night,
    "morning": morning,
    "evening": evening,
    "parse": parse,
    "proof": proof,
    "make": make,
    "verdict": verdict,
    "holder": holder,
    "held": held,
    "step_back": step_back,
    "escape": escape,
    "live": lambda a: [c.to_json() for c in arbiters[a["id"]].live_claims()],
    "stronger": lambda a: [c.instance_id for c in stronger_claims(arbiters[a["id"]])],
    "acquire": lambda a: arbiters[a["id"]].acquire_holder(),
    "drop": lambda a: arbiters[a["id"]].drop_holder(),
    "grab": lambda a: arbiters[a["id"]].set_grab_held(held=a["held"]),
    "release": lambda a: arbiters.pop(a["id"]).release(),
}

for request in sys.stdin:
    question = json.loads(request)
    print(json.dumps(CALLS[question["call"]](question)), flush=True)

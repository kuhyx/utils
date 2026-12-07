"""Rebuild the free-best combo from the benchmark's order.tsv in conf_dir.

Keeps tool-capable models with a big enough prompt window and Tetris score, in
the file's rank order (the combo is a priority chain), and drops every model of
a provider whose connections are all inactive or logged out: OmniRoute hands
such a member's 401 to the caller instead of the next model's answer (a
kilo-gateway login expired on 2026-11-29 and failed a third of the board's free
turns). OmniRoute's own test revives such a login now and then, so one seen dead
is remembered (DEAD_FILE) until a real completion through it answers. `keep_live`
runs after each health tick and re-syncs the combo when that set changes, so a
reconnected provider comes back by itself.
"""

from __future__ import annotations

import csv
import json
import math
import sys
from datetime import UTC, datetime
from typing import TYPE_CHECKING, Any

from omniroute_offload import _gw_api as api
from omniroute_offload import _gw_config as gwc
from omniroute_offload import _gw_health as health
from omniroute_offload import _gw_notify as note

if TYPE_CHECKING:
    from collections.abc import Iterable, Mapping
    from pathlib import Path

    from omniroute_offload._gw_config import Config

MIN_PROMPT = 16_000
MIN_TETRIS = 0.85
# OmniRoute caps a combo's input at its smallest member's limit. A board turn once
# sent 35k+ tokens and grew, so one 32k member failed every turn (T2628); since T2631
# the board's pi turns fit a 32k window (piturn.WINDOW), so 32k members are in again.
MIN_CONTEXT = 32_000
# testStatus (or lastErrorType) of a login that is gone: kuhy reconnects it
DEAD = frozenset({"expired", "unauthorized"})
# state_dir file of logins seen dead; one stays out until a real request answers
DEAD_FILE = "dead_logins.json"
# Room for a reasoning model's thinking before its text: kilo-auto/free spent all of 20 on reasoning and
# answered no text, so a working login read as still dead (2026-11-29 15:02).
PROBE_TOKENS = 300


def _logged_out(conn: dict[str, Any]) -> bool:
    """Say whether a connection's login is gone, by the marks OmniRoute does not reset.

    OmniRoute sets testStatus back from "expired" now and then; a sync then took the
    dead kilo-gateway back, and its very next request answered 401 (2026-11-29
    12:37). Its last error ("unauthorized", newer than its last success) and an
    "invalid" key stay until kuhy reconnects.
    """
    if conn.get("testStatus") in DEAD:
        return True
    data = conn.get("providerSpecificData")
    keys = data.get("apiKeyHealth") if isinstance(data, dict) else None
    keys = list(keys.values()) if isinstance(keys, dict) else []
    success = max(
        (str(k.get("lastSuccess") or "") for k in keys if isinstance(k, dict)),
        default="",
    )
    if keys and all(isinstance(k, dict) and k.get("status") == "invalid" for k in keys):
        return True
    return (
        conn.get("lastErrorType") in DEAD
        and str(conn.get("lastErrorAt") or "") > success
    )


def dead_providers(conns: Iterable[dict[str, Any]]) -> set[str]:
    """Return providers with connections but none usable (inactive or logged out)."""
    usable: dict[str, bool] = {}
    for conn in conns:
        live = bool(conn.get("isActive")) and not _logged_out(conn)
        name = str(conn.get("provider"))
        usable[name] = usable.get(name, False) or live
    return {name for name, live in usable.items() if not live}


def _remembered(cfg: Config) -> dict[str, str]:
    """Return the logins seen dead (provider -> first seen), kept across ticks."""
    try:
        data = json.loads((cfg.state_dir / DEAD_FILE).read_text())
    except OSError, json.JSONDecodeError:
        return {}
    return {str(k): str(v) for k, v in data.items()} if isinstance(data, dict) else {}


def _remember(cfg: Config, dead: dict[str, str]) -> None:
    cfg.state_dir.mkdir(parents=True, exist_ok=True)
    (cfg.state_dir / DEAD_FILE).write_text(json.dumps(dead, sort_keys=True))


def _answers(cfg: Config, model: str) -> bool:
    """Say whether one real completion through `model` (not the combo) answers."""
    try:
        api.chat(cfg, health.secret(cfg, "api_key"), model, PROBE_TOKENS)
    except (api.ApiError, OSError) as err:
        if str(err) == api.EMPTY:  # it answered 200: the login works, only the text ran out of room
            return True
        print(f"still out: {model}: {err}", file=sys.stderr)
        return False
    return True


def still_dead(cfg: Config, seen: set[str], order: Path) -> set[str]:
    """Return providers to leave out: dead now, or seen dead and not yet answering.

    OmniRoute's own credential test passes a logged-out kilo-gateway every few
    minutes (it marks it "active" and clears its last error), so a sync took it
    back and the board's next free turn answered 401 (2026-11-29 12:56). A login
    seen dead stays out until a real completion through one of its models answers.
    """
    dead = _remembered(cfg)
    now = datetime.now(UTC).isoformat()
    for name in seen:
        dead.setdefault(name, now)
    for name in sorted(set(dead) - seen):
        probe = next(iter(ranked_models(order, only=name)), None)
        if probe is None:  # no ranked model left: nothing of it can join the combo
            del dead[name]
        elif _answers(cfg, probe):
            del dead[name]
            print(f"back in: {name} answered a real request", file=sys.stderr)
    _remember(cfg, dead)
    return set(dead)


def ranked_models(
    order: Path,
    dead: Iterable[str] = (),
    contexts: Mapping[str, int] | None = None,
    floor: int = MIN_PROMPT,
    only: str | None = None,
) -> list[str]:
    """Return agent-capable models from order.tsv that pass the filters, best first.

    A model's input limit: the smaller of order.tsv's measured one and OmniRoute's.
    `only` keeps one provider's models.
    """
    gone, known = set(dead), contexts or {}
    with order.open(newline="") as handle:
        rows = list(csv.DictReader(handle, delimiter="\t"))
    return [
        row["model"]
        for row in rows
        if row.get("tools") == "yes"
        and row.get("tetris", "-") != "-"
        and float(row["tetris"]) >= MIN_TETRIS
        and min(float(row.get("max_prompt") or 0), known.get(row["model"], math.inf))
        >= floor
        and row["model"].split("/", 1)[0] not in gone
        and only in (None, row["model"].split("/", 1)[0])
    ]


def _ranked(cfg: Config) -> bool:
    """Say whether order.tsv exists and ranks a model; log why not (needs no login)."""
    order = cfg.conf_dir / "order.tsv"
    if not order.exists():
        print(f"combo kept: no {order}", file=sys.stderr)
        return False
    if not ranked_models(order):
        print(f"combo kept: no model in {order} passes the filter", file=sys.stderr)
        return False
    return True


def _wanted(cfg: Config, admin: api.Admin) -> tuple[list[str], set[str]] | None:
    """Return the combo and the dead providers left out; None (logged) if all dead."""
    order = cfg.conf_dir / "order.tsv"
    dead = still_dead(cfg, dead_providers(admin.providers()), order)
    models = ranked_models(
        cfg.conf_dir / "order.tsv", dead, admin.contexts(), MIN_CONTEXT
    )
    if not models:
        print(
            f"combo kept: no ranked model has a live login and {MIN_CONTEXT} input"
            f" tokens (dead: {', '.join(sorted(dead)) or 'none'})",
            file=sys.stderr,
        )
        return None
    return models, dead


def refresh(cfg: Config) -> bool:
    """Upsert the combo; log and return False when order.tsv is missing or empty."""
    if not _ranked(cfg):
        return False
    admin = api.Admin(cfg, health.secret(cfg, "admin_password"))
    wanted = _wanted(cfg, admin)
    if wanted is None:
        return False
    models, dead = wanted
    admin.upsert_combo(api.COMBO, models)
    left_out = f" (left out, no live login: {', '.join(sorted(dead))})" if dead else ""
    print(f"{api.COMBO}: {' > '.join(models)}{left_out}", file=sys.stderr)
    return True


def keep_live(cfg: Config) -> bool:
    """Re-sync the combo when a provider login died or came back; True if it changed.

    Also puts the hedging config (api.LATENCY) back when the combo lost it (an
    update or the dashboard), quietly: no member changed. Skips while an update
    holds the instance lock; an unreachable API changes nothing.
    """
    with gwc.locked(cfg, blocking=False) as got:
        if not got or not _ranked(cfg):
            return False
        try:
            admin = api.Admin(cfg, health.secret(cfg, "admin_password"))
            wanted = _wanted(cfg, admin)
            if wanted is None:
                return False
            models, dead = wanted
            same = models == admin.combo_models()
            if same and api.LATENCY.items() <= admin.combo_config().items():
                return False
            admin.upsert_combo(api.COMBO, models)
        except (api.ApiError, OSError) as err:
            print(f"combo sync skipped: {err}", file=sys.stderr)
            return False
    if same:
        print(f"combo hedging restored: {api.LATENCY}", file=sys.stderr)
        return True
    left_out = (
        f"; no live login: {', '.join(sorted(dead))} (reconnect in the dashboard)"
        if dead
        else ""
    )
    print(f"combo synced: {' > '.join(models)}{left_out}", file=sys.stderr)
    note.notify(
        cfg,
        f"free-best re-synced{left_out or ': every provider is back'}",
        urgency="low",
    )
    return True

# Copyright (c) 2026 Krzysztof Rudnicki
"""Whether an agent release claim really belongs to a Claude agent's test run.

kuhy, 2026-12-15: "figure out a way where i cannot run it but claude can". A
Claude agent's own test run (cs2-coach's ``e2e_client.py`` drives CS2 on the
desktop) may make the lock that holds the X grab step back for the run. kuhy
must not be able to use that as an escape, so a release claim (app
:data:`AGENT_APP`) counts for a lock only while ALL of these hold, checked on
every step-back tick and queue poll (:func:`honoured`):

1. **It names a lock that is up.** ``released`` is the instance id of a live
   locking claim. No lock, nothing to release: never taken ahead of one.
2. **It runs under a Claude agent, started under that lock.** Walking up from
   the claim's pid reaches a Claude Code CLI process (its executable lives in
   :data:`CLAUDE_VERSIONS`), and every process on the way, the claim's own
   included, started after the lock's claim did. A process left waiting before
   the lock came up fails; with the grab held there is no terminal to start one.
3. **Its process is at most** :data:`MAX_RELEASE_SECONDS` **old** (read from
   ``/proc``, not from the claim, so a written date cannot stretch it).

Anything else is ignored and the lock stays up (fail closed). The release ends
when its process exits: the kernel drops the claim's flock.
:mod:`gatelock.agent_release` is the side that takes one.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from datetime import datetime
import logging
import os
from pathlib import Path
import time
from typing import TYPE_CHECKING, Final

if TYPE_CHECKING:
    from collections.abc import Iterable

    from gatelock._claims import Claim

_logger = logging.getLogger(__name__)

AGENT_APP: Final = "agent_release"
AGENT_RANK: Final = 9000
"""Above every locker, so the holder steps back and newcomers queue behind it."""
MAX_RELEASE_SECONDS: Final = 20 * 60
CLAUDE_VERSIONS: Final = Path.home() / ".local" / "share" / "claude" / "versions"
_MAX_DEPTH: Final = 64
_STARTTIME_FIELD: Final = 19
"""``starttime`` (field 22 of ``/proc/<pid>/stat``), counted after ``comm``."""


@dataclass(frozen=True)
class Proc:
    """One process as ``/proc`` shows it."""

    pid: int
    ppid: int
    start: float
    """Epoch seconds."""
    exe: str
    """The executable's path, "" when unreadable."""


@dataclass(frozen=True)
class ProcTable:
    """Reads processes from ``/proc``; tests point it at a fake tree."""

    root: Path = Path("/proc")
    claude_dir: Path = CLAUDE_VERSIONS
    ticks: int = field(default_factory=lambda: os.sysconf("SC_CLK_TCK"))

    def boot_time(self) -> float:
        """The epoch second the machine booted (``btime``)."""
        for line in (self.root / "stat").read_text(encoding="ascii").splitlines():
            if line.startswith("btime "):
                return float(line.split()[1])
        msg = f"no btime in {self.root / 'stat'}"
        raise OSError(msg)

    def read(self, pid: int, boot: float) -> Proc | None:
        """Process `pid`, or None when it is gone or unreadable."""
        base = self.root / str(pid)
        try:
            stat = (base / "stat").read_text(encoding="utf-8", errors="replace")
            rest = stat[stat.rindex(")") + 2 :].split()
            ppid, ticks = int(rest[1]), int(rest[_STARTTIME_FIELD])
        except OSError, ValueError, IndexError:
            return None
        try:
            exe = str((base / "exe").readlink())
        except OSError:
            exe = ""
        return Proc(pid, ppid, boot + ticks / self.ticks, exe)

    def is_claude(self, proc: Proc) -> bool:
        """Whether `proc` is the Claude Code CLI (a ``(deleted)`` old version too)."""
        return proc.exe != "" and Path(proc.exe).parent == self.claude_dir

    def chain_below_claude(self, pid: int) -> tuple[Proc, ...] | None:
        """`pid` and its ancestors up to (not incl.) the nearest Claude CLI.

        None when no Claude CLI is above it, or the walk breaks.
        """
        try:
            boot = self.boot_time()
        except OSError:
            return None
        chain: list[Proc] = []
        while len(chain) < _MAX_DEPTH and pid > 1:
            proc = self.read(pid, boot)
            if proc is None:
                return None
            if self.is_claude(proc):
                return tuple(chain)
            chain.append(proc)
            pid = proc.ppid
        return None


def _epoch(iso: str) -> float | None:
    try:
        return datetime.fromisoformat(iso).timestamp()
    except ValueError:
        return None


def refusal(pid: int, lock: Claim, procs: ProcTable, now: float) -> str | None:
    """Why process `pid` may not release `lock`, or None (rules 2 and 3)."""
    chain = procs.chain_below_claude(pid)
    if not chain:
        return f"pid {pid} is not run by a Claude agent (no Claude Code CLI above it)"
    since = _epoch(lock.started)
    if since is None:
        return f"{lock.app}'s claim has no readable start"
    early = [p.pid for p in chain if p.start < since]
    if early:
        return (
            f"pid {early[-1]} started before {lock.app}'s lock came up "
            "(a release is never armed ahead of a lock)"
        )
    if now - chain[0].start > MAX_RELEASE_SECONDS:
        return f"pid {pid} is over {MAX_RELEASE_SECONDS // 60} min old"
    return None


_warned: set[tuple[str, str]] = set()


def _valid(
    claim: Claim, claims: tuple[Claim, ...], procs: ProcTable, now: float
) -> bool:
    lock = next(
        (
            c
            for c in claims
            if c.instance_id == claim.released
            and c.app != AGENT_APP
            and c.grab != "none"
        ),
        None,
    )
    why = (
        "it names no live lock"
        if lock is None
        else refusal(claim.pid, lock, procs, now)
    )
    if why is not None and (claim.instance_id, why) not in _warned:
        _warned.add((claim.instance_id, why))
        _logger.warning("agent release %s ignored: %s", claim.instance_id, why)
    return why is None


def honoured(
    claims: Iterable[Claim],
    *,
    procs: ProcTable | None = None,
    now: float | None = None,
) -> tuple[Claim, ...]:
    """`claims` minus every agent release that breaks a rule above."""
    claims = tuple(claims)
    if all(c.app != AGENT_APP for c in claims):
        return claims
    table = procs if procs is not None else ProcTable()
    at = now if now is not None else time.time()
    return tuple(
        c for c in claims if c.app != AGENT_APP or _valid(c, claims, table, at)
    )

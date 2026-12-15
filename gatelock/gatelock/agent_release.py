# Copyright (c) 2026 Krzysztof Rudnicki
"""Release the lock that holds the X grab for a Claude agent's own test run.

    python3 -m gatelock.agent_release --reason "cs2-coach e2e_client --drill nades"

Run it as a child of the test process (cs2-coach's ``e2e_client.py`` does). It
publishes an ``agent_release`` claim above every locker that names the lock
holding the grab; that lock steps back (hides, lets go of the grab, keeps its
claim, so the locks below keep queueing), and every lock that arms meanwhile
queues behind the claim. The first stdout line says what happened:

* ``released: <app> ...`` (then it waits): the grab is free. The release ends
  when the parent (the test) exits, on SIGTERM/SIGINT, or after
  :data:`~gatelock._agent_proof.MAX_RELEASE_SECONDS`; the claim's flock dies
  with this process and the lock re-arms within a second.
* ``free: ...`` exit 3: no lock is up, nothing to release.
* ``pending: ...`` exit 4: a lock is up but holds no grab (e.g. study mode).
* ``refused: ...`` exit 2: not a Claude agent's run, or a pre-armed one.
* ``stuck: ...`` exit 5: the lock did not step back.

kuhy (2026-12-15) cannot use it as an escape: with the grab held he has no
terminal, and every lock checks the claim itself (:mod:`gatelock._agent_proof`:
under a Claude Code CLI, started after the lock, 20 min at most). Nothing here
touches a ledger: the debt is untouched and the lock comes back. Every take,
end and refusal goes to the journal, to :data:`RELEASE_LOG` (cs2-coach shows
it) and to a desktop notification.
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass, field
from datetime import UTC, datetime
import json
import os
from pathlib import Path
import select
import signal
import subprocess
import sys
import syslog
import time
from typing import IO, TYPE_CHECKING, Final
import uuid

from gatelock._agent_proof import (
    AGENT_APP,
    AGENT_RANK,
    MAX_RELEASE_SECONDS,
    ProcTable,
    refusal,
)
from gatelock._claimfile import CLAIMS_DIRNAME
from gatelock._claims import Claim, _try_lock, default_runtime_dir, live_claims

if TYPE_CHECKING:
    from collections.abc import Callable, Sequence

_DATA_HOME: Final = Path(os.environ.get("XDG_DATA_HOME", Path.home() / ".local/share"))
RELEASE_LOG: Final = _DATA_HOME / "gatelock" / "agent_releases.jsonl"
STEP_BACK_SECONDS: Final = 15.0
EXIT_REFUSED, EXIT_FREE, EXIT_PENDING, EXIT_STUCK = 2, 3, 4, 5
MIN_REASON: Final = 10


def _notify(title: str, body: str) -> None:
    try:
        subprocess.run(
            ["notify-send", "-a", "gatelock", "-u", "critical", title, body],
            check=False,
            capture_output=True,
            timeout=5,
        )
    except (OSError, subprocess.TimeoutExpired) as exc:
        syslog.syslog(syslog.LOG_WARNING, f"notify-send failed: {exc}")


def _journal(text: str) -> None:
    syslog.openlog("gatelock-agent-release", 0, syslog.LOG_USER)
    syslog.syslog(syslog.LOG_WARNING, text)


@dataclass
class Env:
    """Where a release looks and reports; tests swap every part."""

    claims_dir: Path = field(
        default_factory=lambda: default_runtime_dir() / CLAIMS_DIRNAME
    )
    log: Path = RELEASE_LOG
    procs: ProcTable = field(default_factory=ProcTable)
    journal: Callable[[str], None] = _journal
    notify: Callable[[str, str], None] = _notify
    clock: Callable[[], float] = time.time
    sleep: Callable[[float], None] = time.sleep

    def audit(self, event: str, text: str, **extra: object) -> None:
        """Journal line + release log row (an unwritable log is journaled)."""
        self.journal(f"{event}: {text}")
        row = {"event": event, "at": datetime.now(tz=UTC).isoformat(), "text": text}
        try:
            self.log.parent.mkdir(parents=True, exist_ok=True)
            with self.log.open("a", encoding="utf-8") as out:
                out.write(json.dumps(row | extra) + "\n")
        except OSError as exc:
            self.journal(f"could not append to {self.log}: {exc}")


def holder(claims: Sequence[Claim]) -> Claim | None:
    """The lock that holds the grab now (highest rank), agent releases aside."""
    held = [
        c for c in claims if c.app != AGENT_APP and c.grab_held and c.grab != "none"
    ]
    return held[0] if held else None


def _publish(env: Env, lock: Claim) -> IO[str]:
    claim = Claim(
        app=AGENT_APP,
        rank=AGENT_RANK,
        pid=os.getpid(),
        started=datetime.now(tz=UTC).isoformat(),
        grab="global",
        disable_vt=True,
        instance_id=uuid.uuid4().hex,
        released=lock.instance_id,
    )
    env.claims_dir.mkdir(parents=True, exist_ok=True)
    path = env.claims_dir / f"{AGENT_RANK:04d}-{claim.pid}-{claim.instance_id}.json"
    handle = path.open("a+", encoding="utf-8")
    if not _try_lock(handle):  # pragma: no cover - a fresh uuid's file is never held
        handle.close()
        raise OSError(path)
    handle.truncate(0)
    handle.write(claim.to_json())
    handle.flush()
    return handle


def _stepped_back(env: Env, lock: Claim) -> bool:
    deadline = env.clock() + STEP_BACK_SECONDS
    while env.clock() < deadline:
        now = {c.instance_id: c for c in live_claims(env.claims_dir)}
        if lock.instance_id not in now or not now[lock.instance_id].grab_held:
            return True
        env.sleep(0.2)
    return False


def wait_owner(owner: int, seconds: float) -> str:
    """Block until process `owner` exits or `seconds` pass; say which."""
    try:
        fd = os.pidfd_open(owner)
    except ProcessLookupError:
        return "its test process exited"
    try:
        ready, _, _ = select.select([fd], [], [], seconds)
    finally:
        os.close(fd)
    return "its test process exited" if ready else f"the {seconds / 60:.0f} min cap"


def _end(env: Env, handle: IO[str], lock: Claim, since: float, why: str) -> None:
    Path(handle.name).unlink(missing_ok=True)
    handle.close()
    took = env.clock() - since
    env.audit(
        "end",
        f"{lock.app}'s lock is back after {took:.0f} s ({why})",
        lock=lock.app,
        seconds=round(took),
    )
    env.notify(
        f"{lock.app} lock is back",
        f"Claude's test release ended after {took / 60:.1f} min ({why}).",
    )


def run(
    reason: str,
    minutes: float,
    env: Env,
    wait: Callable[[int, float], str] = wait_owner,
) -> int:
    """Take the release, hold it until the test ends, give it back. Exit code."""
    claims = live_claims(env.claims_dir)
    lock = holder(claims)
    if lock is None:
        pending = [c.app for c in claims if c.app != AGENT_APP and c.grab != "none"]
        print(
            f"pending: {', '.join(pending)} up but no grab held"
            if pending
            else "free: no lock is up",
            flush=True,
        )
        return EXIT_PENDING if pending else EXIT_FREE
    owner = os.getppid()
    why = refusal(os.getpid(), lock, env.procs, env.clock())
    if why is not None:
        env.audit("refused", f"{reason}: {why}", lock=lock.app, pid=os.getpid())
        print(f"refused: {why}", flush=True)
        return EXIT_REFUSED
    handle = _publish(env, lock)
    since = env.clock()
    cap = min(minutes * 60, MAX_RELEASE_SECONDS)
    env.audit(
        "start",
        f"{lock.app} steps back for a Claude test: {reason}",
        lock=lock.app,
        reason=reason,
        pid=os.getpid(),
        owner=owner,
        cap_s=round(cap),
    )
    env.notify(
        "Lock released for a Claude test",
        f"{lock.app} steps back for: {reason}. Back within {cap / 60:.0f} min.",
    )
    ended = "it was stopped"
    try:
        if not _stepped_back(env, lock):
            print(f"stuck: {lock.app} still holds the grab", flush=True)
            ended = "the lock did not step back"
            return EXIT_STUCK
        print(
            f"released: {lock.app} (rank {lock.rank}) for at most {cap / 60:.0f} min",
            flush=True,
        )
        ended = wait(owner, cap)
        return 0
    finally:
        _end(env, handle, lock, since, ended)


def _stop(_sig: int, _frame: object) -> None:
    raise SystemExit(0)


def main(argv: list[str] | None = None) -> int:
    """CLI entry point."""
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument(
        "--reason", required=True, help="what the agent is testing (10+ chars)"
    )
    ap.add_argument("--minutes", type=float, default=MAX_RELEASE_SECONDS / 60)
    args = ap.parse_args(argv)
    if len(args.reason.strip()) < MIN_REASON:
        ap.error("--reason needs 10+ characters")
    signal.signal(signal.SIGTERM, _stop)
    signal.signal(signal.SIGINT, _stop)
    return run(args.reason.strip(), args.minutes, Env())


if __name__ == "__main__":
    sys.exit(main())

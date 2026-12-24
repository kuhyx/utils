# Copyright (c) 2026 Krzysztof Rudnicki
"""Agent releases: only a Claude agent's fresh test run makes a lock step back."""

from __future__ import annotations

from dataclasses import replace
import json
import os
from pathlib import Path
import signal
import subprocess
from typing import TYPE_CHECKING
from unittest.mock import MagicMock, patch

import pytest

from gatelock import Arbiter, agent_release as AR
from gatelock._agent_proof import (
    AGENT_APP,
    MAX_RELEASE_SECONDS,
    ProcTable,
    _warned,
    honoured,
    refusal,
)
from gatelock._claims import Claim, live_claims
from gatelock._queue import stronger_claims

if TYPE_CHECKING:
    from collections.abc import Iterator

BOOT = 1_000_000.0
TICKS = 100
CLAUDE = 10
LOCK_AT = "1970-01-12T14:00:00+00:00"  # epoch 1_000_800
LOCK_EPOCH = 1_000_800.0


class Tree:
    """A fake /proc: claude (pid CLAUDE) and whatever is added below it."""

    def __init__(self, root: Path) -> None:
        self.proc = root / "proc"
        self.versions = root / "versions"
        self.versions.mkdir(parents=True)
        (self.versions / "2.1.347").touch()
        (self.proc).mkdir()
        (self.proc / "stat").write_text("cpu 1 2\nbtime 1000000\n", encoding="ascii")
        self.add(CLAUDE, 1, 0.0, self.versions / "2.1.347")

    def add(self, pid: int, ppid: int, start: float, exe: Path | None = None) -> None:
        d = self.proc / str(pid)
        d.mkdir()
        fields = ["S", str(ppid)] + ["0"] * 17 + [str(int(start * TICKS)), "0"]
        (d / "stat").write_text(f"{pid} (a (odd) name) {' '.join(fields)}\n")
        if exe is not None:
            (d / "exe").symlink_to(exe)

    def table(self) -> ProcTable:
        return ProcTable(root=self.proc, claude_dir=self.versions, ticks=TICKS)


@pytest.fixture
def tree(tmp_path: Path) -> Tree:
    _warned.clear()
    return Tree(tmp_path)


def lock_claim(**kw: object) -> Claim:
    base = Claim("leetcode_guard", 125, 5, LOCK_AT, "global", True, "L", True)
    return replace(base, **kw)  # type: ignore[arg-type]


def agent(pid: int, **kw: object) -> Claim:
    base = Claim(AGENT_APP, 9000, pid, LOCK_AT, "global", True, "A", False, "L")
    return replace(base, **kw)  # type: ignore[arg-type]


def test_a_fresh_run_under_claude_may_release(tree: Tree) -> None:
    tree.add(20, CLAUDE, 900.0, Path("/usr/bin/zsh"))
    tree.add(21, 20, 901.0)  # exe unreadable: still a process on the way
    now = BOOT + 1000
    assert refusal(21, lock_claim(), tree.table(), now) is None
    claims = (agent(21), lock_claim())
    assert honoured(claims, procs=tree.table(), now=now) == claims


def test_not_under_claude_started_before_the_lock_or_too_old(tree: Tree) -> None:
    tree.add(30, 1, 900.0)
    tree.add(40, CLAUDE, 700.0)  # a waiting loop from before the lock
    tree.add(41, 40, 900.0)
    t = tree.table()
    assert "not run by a Claude agent" in str(refusal(30, lock_claim(), t, BOOT + 900))
    assert "not run by a Claude agent" in str(refusal(99, lock_claim(), t, BOOT + 900))
    assert "started before" in str(refusal(41, lock_claim(), t, BOOT + 900))
    late = BOOT + 900 + MAX_RELEASE_SECONDS + 1
    tree.add(50, CLAUDE, 900.0)
    assert "min old" in str(refusal(50, lock_claim(), t, late))
    assert "no readable start" in str(refusal(50, lock_claim(started="x"), t, BOOT))


def test_unreadable_proc_and_deep_trees_are_refused(tree: Tree) -> None:
    (tree.proc / "stat").write_text("cpu 1\n", encoding="ascii")
    assert tree.table().chain_below_claude(CLAUDE) is None
    (tree.proc / "stat").unlink()
    assert tree.table().chain_below_claude(CLAUDE) is None
    (tree.proc / "stat").write_text("btime 1000000\n", encoding="ascii")
    for pid in range(100, 170):
        tree.add(pid, pid + 1, 900.0)
    assert tree.table().chain_below_claude(100) is None
    (tree.proc / "60").mkdir()
    (tree.proc / "60" / "stat").write_text("60 (x) S\n")
    assert tree.table().chain_below_claude(60) is None


def test_honoured_drops_a_bad_release_and_warns_once(
    tree: Tree, caplog: pytest.LogCaptureFixture
) -> None:
    tree.add(30, 1, 900.0)
    lock = lock_claim()
    bad = (agent(30), lock, agent(31, instance_id="B", released="gone"))
    for _ in range(2):
        assert honoured(bad, procs=tree.table(), now=BOOT + 900) == (lock,)
    assert caplog.text.count("names no live lock") == 1
    plain = (lock,)
    assert honoured(plain) is not None
    weak = (agent(30), lock_claim(grab="none"))
    assert honoured(weak, procs=tree.table()) == (weak[1],)


def test_a_lock_steps_back_only_for_an_honoured_release(tmp_path: Path) -> None:
    lock = Arbiter(
        "leetcode_guard", 125, grab="global", disable_vt=True, runtime_dir=tmp_path
    )
    lock.publish()
    other = Arbiter(
        AGENT_APP, 9000, grab="global", disable_vt=True, runtime_dir=tmp_path
    )
    other.publish()  # an agent claim with no lock named: ignored
    assert stronger_claims(lock) == ()
    lock.release()
    other.release()


class Run:
    def __init__(self, tmp: Path) -> None:
        self.notes: list[tuple[str, str]] = []
        self.lines: list[str] = []
        self.now = 0.0
        self.env = AR.Env(
            claims_dir=tmp / "claims",
            log=tmp / "log" / "r.jsonl",
            procs=MagicMock(),
            journal=self.lines.append,
            notify=lambda t, b: self.notes.append((t, b)),
            clock=lambda: self.now,
            sleep=self.tick,
        )
        self.lock = Arbiter(
            "cs2_guard", 120, grab="global", disable_vt=True, runtime_dir=tmp
        )

    def tick(self, s: float) -> None:
        self.now += s

    def rows(self) -> list[dict[str, object]]:
        return [json.loads(x) for x in self.env.log.read_text().splitlines()]


@pytest.fixture
def run(tmp_path: Path) -> Iterator[Run]:
    r = Run(tmp_path)
    yield r
    r.lock.release()


def test_free_and_pending(run: Run, capsys: pytest.CaptureFixture[str]) -> None:
    assert AR.run("cs2 e2e client", 20, run.env) == AR.EXIT_FREE
    run.lock.publish()
    assert AR.run("cs2 e2e client", 20, run.env) == AR.EXIT_PENDING
    assert "pending: cs2_guard" in capsys.readouterr().out


def test_refused_is_audited(run: Run, capsys: pytest.CaptureFixture[str]) -> None:
    run.lock.publish()
    run.lock.set_grab_held(held=True)
    with patch.object(AR, "refusal", return_value="not an agent"):
        assert AR.run("cs2 e2e client", 20, run.env) == AR.EXIT_REFUSED
    assert "refused: not an agent" in capsys.readouterr().out
    assert run.rows()[0]["event"] == "refused"
    assert run.notes == []


def test_stuck_lock_ends_the_release(run: Run) -> None:
    run.lock.publish()
    run.lock.set_grab_held(held=True)
    with patch.object(AR, "refusal", return_value=None):
        assert AR.run("cs2 e2e client", 20, run.env) == AR.EXIT_STUCK
    assert [r["event"] for r in run.rows()] == ["start", "end"]
    assert live_claims(run.env.claims_dir) == (run.lock.claim,)


def test_a_release_holds_until_the_test_exits(
    run: Run, capsys: pytest.CaptureFixture[str]
) -> None:
    run.lock.publish()
    run.lock.set_grab_held(held=True)
    seen: list[tuple[str, ...]] = []

    def wait(owner: int, cap: float) -> str:
        seen.append(tuple(c.app for c in live_claims(run.env.claims_dir)))
        assert owner == os.getppid()
        assert cap == 5 * 60
        run.now += 60
        return "its test process exited"

    def step_back(s: float) -> None:
        run.lock.set_grab_held(held=False)

    run.env.sleep = step_back
    with patch.object(AR, "refusal", return_value=None):
        assert AR.run("cs2 e2e client", 5, run.env, wait) == 0
    assert seen == [(AGENT_APP, "cs2_guard")]
    assert "released: cs2_guard" in capsys.readouterr().out
    start, end = run.rows()
    assert start["lock"] == "cs2_guard"
    assert end["seconds"] == 60
    assert [t for t, _ in run.notes] == [
        "Lock released for a Claude test",
        "cs2_guard lock is back",
    ]
    assert live_claims(run.env.claims_dir) == (run.lock.claim,)


def test_an_unwritable_log_is_journaled(run: Run) -> None:
    run.env.log.parent.mkdir()
    run.env.log.mkdir()
    run.env.audit("refused", "x")
    assert "could not append" in run.lines[-1]


def test_wait_owner() -> None:
    assert AR.wait_owner(2**22 + 7, 1) == "its test process exited"
    child = subprocess.Popen(["sleep", "5"])
    assert AR.wait_owner(child.pid, 0.05) == "the 0 min cap"
    child.kill()
    assert AR.wait_owner(child.pid, 5) == "its test process exited"
    child.wait()


def test_notify_journal_and_main() -> None:
    with patch.object(AR.subprocess, "run") as sp:
        AR._notify("t", "b")
        sp.side_effect = OSError("no notify-send")
        with patch.object(AR.syslog, "syslog") as sl:
            AR._notify("t", "b")
        assert "notify-send failed" in sl.call_args.args[1]
    with patch.object(AR.syslog, "syslog") as sl, patch.object(AR.syslog, "openlog"):
        AR._journal("hi")
    sl.assert_called_once()
    with pytest.raises(SystemExit):
        AR.main(["--reason", "short"])
    with (
        patch.object(AR, "run", return_value=3) as r,
        patch.object(AR.signal, "signal"),
    ):
        assert AR.main(["--reason", "a long enough reason"]) == 3
    assert r.call_args.args[:2] == ("a long enough reason", 20)
    with pytest.raises(SystemExit):
        AR._stop(signal.SIGTERM, None)
    assert AR.holder([]) is None

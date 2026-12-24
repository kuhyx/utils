"""A pytest plugin that stops starting tests when the gate's time is spent.

A commit or push gate has a hard limit of 10 s (gate_cap.sh), and a change can
reach more tests than fit in it. This plugin runs as many as fit and says how
many are left for CI, which always runs all of them. A test that failed in
time still fails the gate.

Use: PYTHONPATH=~/src/utils/gate_cap pytest -p gate_budget --gate-budget=6
Put the test files most likely to fail first: they are run in the given order.
Works with and without pytest-xdist. Off without --gate-budget.
"""

from __future__ import annotations

import time

import pytest

OPTION = "--gate-budget"


def pytest_addoption(parser: pytest.Parser) -> None:
    """Add the option that turns the plugin on."""
    parser.addoption(
        OPTION, type=float, default=0.0, metavar="SECONDS",
        help="start no test after this many seconds; the rest is left to CI",
    )


def pytest_configure(config: pytest.Config) -> None:
    """Start the clock, in the main process only (xdist workers have none)."""
    seconds = config.getoption(OPTION)
    if seconds > 0 and not hasattr(config, "workerinput"):
        config.pluginmanager.register(_Budget(seconds), "gate-budget-clock")


class _Budget:
    """The clock and the counts of one run."""

    def __init__(self, seconds: float) -> None:
        self.seconds = seconds
        self.end = time.monotonic() + seconds
        self.ran = 0
        self.total = 0
        self.stopped = False
        self.session: pytest.Session | None = None

    def pytest_sessionstart(self, session: pytest.Session) -> None:
        """Keep the session: a report hook gets none."""
        self.session = session

    def pytest_collection_finish(self, session: pytest.Session) -> None:
        """Count the tests of a run without xdist."""
        self.total = len(session.items)

    @pytest.hookimpl(optionalhook=True)
    def pytest_xdist_node_collection_finished(self, ids: list[str]) -> None:
        """Count the tests of a run with xdist: every worker has them all."""
        self.total = len(ids)

    def pytest_runtest_logfinish(self) -> None:
        """After each test: ask pytest to stop once the time is spent."""
        self.ran += 1
        if self.session and self.ran < self.total and time.monotonic() >= self.end:
            self.stopped = True
            self.session.shouldstop = f"gate budget of {self.seconds:g} s spent"

    @pytest.hookimpl(tryfirst=True)
    def pytest_sessionfinish(self, session: pytest.Session, exitstatus: int) -> None:
        """A run that only ran out of time passes; one with a failure does not."""
        if self.stopped and exitstatus == pytest.ExitCode.INTERRUPTED:
            session.exitstatus = (
                pytest.ExitCode.TESTS_FAILED if session.testsfailed
                else pytest.ExitCode.OK
            )

    def pytest_terminal_summary(
        self, terminalreporter: pytest.TerminalReporter
    ) -> None:
        """Say what was not run, so that nobody reads it as a full pass."""
        if self.stopped:
            terminalreporter.write_line(
                f"gate_budget: {self.ran} of {self.total} tests ran in "
                f"{self.seconds:g} s; the other {self.total - self.ran} are left to CI"
            )

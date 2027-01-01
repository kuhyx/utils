"""Run the compiled Dart twin of a Python program of this repo, when there is one.

For programs that keep their path or module name, because others call them by
it. `UTILS_GATE=python` runs the Python code in them: that is the way back.
Only the standard library is imported here: a program asks before its own.
"""

from __future__ import annotations

import os
import signal
import subprocess
import sys
from pathlib import Path

UTILS = Path(__file__).resolve().parent.parent
GATE = UTILS / "scripts/dart_gate.sh"
NO_GATE = 125  # what dart_gate.sh says when there is no compiled program


def hand_over(package: str, program: str, *words: str, **environment: str) -> None:
    """End this process with the exit code of the Dart twin; return when there is none.

    The twin is `program` in the bin/ of `package`. It gets `words`, then the
    arguments of this process.
    """
    if os.environ.get("UTILS_GATE") == "python":
        return
    # dart_gate.sh becomes the program, so a signal passed on reaches it. Ctrl-C
    # reaches both: here it must not end the wait.
    was = {number: signal.getsignal(number) for number in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP)}
    signal.signal(signal.SIGINT, lambda *_: None)
    twin = subprocess.Popen([str(GATE), package, program, *words, *sys.argv[1:]], env={**os.environ, **environment})
    for number in (signal.SIGTERM, signal.SIGHUP):
        signal.signal(number, lambda got, _: twin.send_signal(got))
    code = twin.wait()
    if code != NO_GATE:
        sys.exit(code if code >= 0 else 128 - code)
    for number, handler in was.items():
        signal.signal(number, handler)

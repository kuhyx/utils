#!/usr/bin/python3
# Copyright (c) 2026 Krzysztof Rudnicki
"""The Python twin of ``gatelock-demo``: the same words, options and lines.

``tool/verify_nested.dart`` runs both on a hidden screen, alone and mixed, so
that one test says whether a lock app may go from one to the other. It goes
away with the Python ``gatelock``.

Usage: ``twin_lock.py APP RANK [--credit FILE]``, always a hard lock.
"""

from __future__ import annotations

import logging
import os
from pathlib import Path
import sys
import tkinter as tk
from typing import TYPE_CHECKING

from gatelock import (
    Arbiter,
    GateRoot,
    LockConfig,
    LockWindow,
    wait_for_turn,
    wait_for_x_server,
    watch_credit,
)

if TYPE_CHECKING:
    from gatelock import SurfaceInfo

REPORT_MS = 250


def _say(text: str) -> None:
    sys.stdout.write(f"{text}\n")
    sys.stdout.flush()


class _Twin:
    """The hooks object, as each real locker is."""

    def __init__(self, app: str, rank: int, credit: str | None) -> None:
        self.app = app
        self.buttons: dict[str, tk.Button] = {}
        self.fields: dict[str, tk.Entry] = {}
        config = LockConfig(mode="hard", app_name=app, rank=rank)
        arbiter = Arbiter(app, rank, grab=config.resolved_grab(), disable_vt=True)
        arbiter.publish()
        wait_for_turn(arbiter)
        arbiter.acquire_holder()
        self.root = GateRoot(className=app)
        self.text = tk.StringVar(self.root)
        self.lock = LockWindow(self.root, config, self, arbiter=arbiter)
        self.lock.setup()
        _say("ARMED")
        self.lock.grab_input()
        if credit:
            path = Path(credit)
            watch_credit(self.root, [path], lambda: _credited(path), self.lock.close)
        self.root.after(REPORT_MS, self.report)

    def report(self) -> None:
        """Say who has the grab and where the button is."""
        _say(f"GRAB {int(self.lock.recovery.holds_grab())}")
        for button in self.buttons.values():
            if button.winfo_ismapped():
                x = button.winfo_rootx() + button.winfo_width() // 2
                y = button.winfo_rooty() + button.winfo_height() // 2
                _say(f"BTN {x} {y}")
                break
        self.root.after(REPORT_MS, self.report)

    def clicked(self) -> None:
        """End the lock, as a solve does."""
        _say("CLICKED")
        self.lock.close()

    def entered(self, _event: object) -> None:
        """Do what the word in the field says."""
        word = self.text.get()
        _say(f"TEXT {word}")
        self.text.set("")
        if word == "open":
            self.lock.close()
        elif word == "boom":
            raise ValueError(word)

    # -- LockWindowHooks ---------------------------------------------------
    def build_surface(self, parent: tk.Misc, surface: SurfaceInfo) -> None:
        """Draw the field and the button of one monitor."""
        name = surface.output_name
        field = tk.Entry(parent, textvariable=self.text)
        field.bind("<Return>", self.entered)
        field.place(relx=0.5, rely=0.4, width=240, anchor="center")
        button = tk.Button(parent, text=self.app, command=self.clicked)
        button.place(relx=0.5, rely=0.5, width=240, height=90, anchor="center")
        self.fields[name], self.buttons[name] = field, button

    def teardown_surface(self, surface: SurfaceInfo) -> None:
        """Forget the monitor that went dark."""
        del self.fields[surface.output_name], self.buttons[surface.output_name]

    def on_focus_ready(self, surface: SurfaceInfo | None) -> None:
        """Give the keys to the field."""
        if surface is not None:
            self.fields[surface.output_name].focus_force()

    def on_callback_error(self) -> None:
        """Say that a callback raised; the lock goes on."""
        _say("ERROR callback")

    def on_close(self) -> None:
        """Nothing to give back."""


def _credited(path: Path) -> bool:
    if not path.exists():
        return False
    word = path.read_text(encoding="utf-8").strip()
    if word == "yes":
        return True
    msg = f"the sync is dead: {word}"
    raise ValueError(msg)


def main(argv: list[str]) -> int:
    """Lock until it is over; 2 when it was started wrongly."""
    if not os.environ.get("GATELOCK_RUNTIME_DIR"):
        sys.stderr.write("twin_lock: set GATELOCK_RUNTIME_DIR to a test folder\n")
        return 2
    logging.basicConfig(level=logging.INFO)
    credit = argv[argv.index("--credit") + 1] if "--credit" in argv else None
    wait_for_x_server()
    _Twin(argv[0], int(argv[1]), credit).lock.run()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

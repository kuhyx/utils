# Copyright (c) 2026 Krzysztof Rudnicki
"""Read a switch file: one ``YYYY-MM-DD`` line that moves a parked date.

Shared by the leisure switch (``/etc/leisure-watch/leisure_from``) and the
07:00 switch (``/etc/wake-alarm/seven_from``). Both are root:root 0644 files
that a go-live step writes once; this module only reads them.
"""

from __future__ import annotations

from datetime import date
import os
import re
import stat
from typing import TYPE_CHECKING, Final

if TYPE_CHECKING:
    from pathlib import Path

_MAX_BYTES: Final = 64
# Checked before fromisoformat, which also takes "20261020" and "2026-W43-2".
_ISO_DAY: Final = re.compile(r"[0-9]{4}-[0-9]{2}-[0-9]{2}\n?")
# NONBLOCK: a FIFO planted there must not hang the root daemon on open().
_OPEN_FLAGS: Final = os.O_RDONLY | os.O_NONBLOCK | os.O_NOFOLLOW | os.O_CLOEXEC


def read_day(path: Path) -> date | None:
    """The date in ``path`` if it is a small regular file holding one; else None.

    Raises:
        OSError: ``path`` cannot be opened or read.
        ValueError: The bytes are not ASCII or not a real date.
    """
    fd = os.open(path, _OPEN_FLAGS)
    try:
        if not stat.S_ISREG(os.fstat(fd).st_mode):
            return None
        raw = os.read(fd, _MAX_BYTES + 1)
    finally:
        os.close(fd)
    text = raw.decode("ascii")
    if len(raw) > _MAX_BYTES or not _ISO_DAY.fullmatch(text):
        return None
    return date.fromisoformat(text.rstrip("\n"))


def switch_day(path: Path, parked: date) -> date:
    """The switch file's date, else ``parked``. Never raises.

    Read afresh on every call (a go-live can write it mid-run), never following
    a symlink or blocking on a FIFO. Anything but a regular file of at most
    64 bytes holding exactly ``YYYY-MM-DD`` (one optional newline) -- missing,
    unreadable, garbage, an impossible date -- is ``parked``.
    """
    try:
        day = read_day(path)
    except OSError, ValueError:  # UnicodeDecodeError is a ValueError
        return parked
    return parked if day is None else day

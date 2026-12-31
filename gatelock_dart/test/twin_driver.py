# Copyright (c) 2026 Krzysztof Rudnicki
"""Runs the Python gatelock logic for ``twin_test.dart``."""

from __future__ import annotations

from datetime import UTC, datetime
import json
import logging
from pathlib import Path
import sys

from gatelock.log_integrity import compute_entry_hmac, verify_entry_hmac
from gatelock.night_lockdown import evening_lockdown_today

logging.disable(logging.CRITICAL)


def answer(ask: dict) -> object:
    """The result of one call."""
    path = Path(ask["path"])
    if ask["call"] == "sign":
        return compute_entry_hmac(ask["entry"], key_file=path)
    if ask["call"] == "verify":
        return verify_entry_hmac(ask["entry"], key_file=path)
    locked = evening_lockdown_today(path, datetime.fromtimestamp(ask["now"], tz=UTC))
    return None if locked is None else int(locked.timestamp())


for request in sys.stdin:
    print(json.dumps(answer(json.loads(request))), flush=True)

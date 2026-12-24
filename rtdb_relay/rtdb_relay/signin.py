# Copyright (c) 2026 Krzysztof Rudnicki. MIT License.
"""Sign a PC worker in: the settings, session and passphrase in ~/.config."""

from __future__ import annotations

import asyncio
from dataclasses import dataclass
from pathlib import Path
from typing import TYPE_CHECKING

from crdt_sync import (
    ConfigError,
    FirebaseAuthError,
    FirebaseConfig,
    FirebaseTokenProvider,
    credential_store_for,
)

from rtdb_relay.rtdb import Rtdb, RtdbError

if TYPE_CHECKING:
    from collections.abc import Awaitable, Callable

    import httpx

    from rtdb_relay.seal import Sealer


class SetupError(RuntimeError):
    """The worker cannot start: no settings, no sign-in or no passphrase."""


@dataclass(frozen=True)
class Endpoint:
    """The database, and the way to get a token for it."""

    url: str
    token: Callable[[], Awaitable[str]]
    http: Callable[[], httpx.AsyncClient | None] = lambda: None

    def client(self, root: str = "", sealer: Sealer | None = None) -> Rtdb:
        """Build a client for the nodes under ``root``."""
        return Rtdb(self.url, self.token, self.http(), root=root, sealer=sealer)


def connect(app: str) -> Endpoint:
    """Sign in with the session crdt-sync's ``seed_session`` made for ``app``."""
    try:
        config = FirebaseConfig.load()
    except ConfigError as err:
        msg = f"no settings for the database ({err})"
        raise SetupError(msg) from err
    provider = FirebaseTokenProvider(config.api_key, credential_store_for(app))
    if not provider.has_session():
        msg = f"no sign-in in ~/.config/{app}: run crdt-sync's seed_session"
        raise SetupError(msg)

    async def token() -> str:
        try:
            return str(await asyncio.to_thread(provider.id_token))
        except FirebaseAuthError as err:
            msg = f"the sign-in failed: {err}"
            raise RtdbError(msg) from None

    return Endpoint(config.database_url, token)


def passphrase(home: Path | None = None) -> str:
    """Read the passphrase that all synced apps of the owner share."""
    path = (home or Path.home()) / ".config/crdt-sync/password"
    try:
        text = path.read_text(encoding="utf-8").strip()
    except OSError as err:
        msg = f"no passphrase for the sync ({err.strerror})"
        raise SetupError(msg) from err
    if not text:
        msg = "the passphrase for the sync is empty"
        raise SetupError(msg)
    return text

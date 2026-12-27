# Copyright (c) 2026 Krzysztof Rudnicki. MIT License.
"""Request ids and the claim lease on ``requests/{rid}/claim``.

The claim node is ``{"by", "lease_until", "attempt", "phase", "at"}`` (ms),
the format the tutor's worker writes. One :class:`Lease` per request is the
only writer of its claim: it holds the current ETag, so renewals never race
each other into a 412 of our own making.
"""

from __future__ import annotations

import logging
import re
from typing import TYPE_CHECKING, Any, Final

from rtdb_relay.rtdb import ConflictError, RtdbError

if TYPE_CHECKING:
    from collections.abc import Callable

    from rtdb_relay.rtdb import Rtdb

RID: Final = re.compile(r"[0-9A-HJKMNP-TV-Z]{26}", re.ASCII)
LEASE_S: Final = 300.0
RENEW_S: Final = 60.0
_logger = logging.getLogger(__name__)


def valid_rid(rid: str) -> bool:
    """Whether ``rid`` is a ULID (the only keys a path is built from)."""
    return bool(RID.fullmatch(rid))


def ms(t: float) -> int:
    """Unix seconds -> unix ms."""
    return int(t * 1000)


def claimable(claim: object, now: float, own: str = "") -> bool:
    """Null, a lease that ran out, or ``own`` (a dead process of this worker).

    The caller has checked there is no result.
    """
    if not isinstance(claim, dict):
        return True
    lease = claim.get("lease_until")
    mine = bool(own) and claim.get("by") == own
    return mine or not isinstance(lease, (int, float)) or lease < ms(now)


class Lease:
    """A claim this worker holds: attempt number, phase and current ETag."""

    def __init__(
        self, rtdb: Rtdb, rid: str, worker: str, now: Callable[[], float]
    ) -> None:
        """Not yet taken; see :meth:`take`."""
        self._rtdb, self.rid, self._worker, self._now = rtdb, rid, worker, now
        self.attempt = 0
        self.phase = "claimed"
        self._etag = ""

    @property
    def path(self) -> str:
        """``requests/{rid}/claim``."""
        return f"requests/{self.rid}/claim"

    def _node(self) -> dict[str, Any]:
        now = self._now()
        return {
            "by": self._worker,
            "lease_until": ms(now + LEASE_S),
            "attempt": self.attempt,
            "phase": self.phase,
            "at": ms(now),
        }

    async def take(self) -> bool:
        """Claim the request and check that it still exists.

        False: someone else holds it, the race was lost, the client withdrew
        it, or that could not be checked. The caller must not run it then.

        A client withdraws an unclaimed request by deleting the whole node on
        that node's ETag. Once the claim is written that delete fails, but one
        that landed before it leaves no trace in the claim node (``None`` is
        claimable), so ``req`` is read back after the claim is won.
        """
        current, etag = await self._rtdb.get_etag(self.path)
        if not claimable(current, self._now(), self._worker):
            return False
        before = current.get("attempt", 0) if isinstance(current, dict) else 0
        self.attempt = (before if isinstance(before, int) else 0) + 1
        try:
            written, self._etag = await self._rtdb.put_etag(
                self.path, self._node(), etag
            )
        except ConflictError:
            _logger.warning("another worker claimed %s first", self.rid)
            return False
        if await self._still_requested():
            return True
        await self._release(written)
        return False

    async def _still_requested(self) -> bool:
        """Whether ``req`` is surely there (False when it cannot be read).

        Raw and shallow: a sealed or large body is neither opened nor fetched.
        """
        raw = self._rtdb.at(self._rtdb.root)
        try:
            req = await raw.get(f"requests/{self.rid}/req", {"shallow": "true"})
        except RtdbError as err:
            _logger.warning("not running %s, cannot check it: %s", self.rid, err)
            return False
        if req is None:
            _logger.warning("%s was withdrawn before it was claimed", self.rid)
        return req is not None

    async def _release(self, written: object) -> None:
        """Delete the claim if it is still the one ``written`` by :meth:`take`.

        A failure is only logged: the lease runs out, and this worker may
        claim it again before that.
        """
        try:
            current, etag = await self._rtdb.get_etag(self.path)
            if current == written:
                await self._rtdb.delete(self.path, if_match=etag)
        except RtdbError as err:
            _logger.warning("could not release the claim on %s: %s", self.rid, err)

    async def renew(self, phase: str | None = None) -> None:
        """Extend the lease (and move to ``phase``); a lost race is only logged."""
        if phase is not None:
            self.phase = phase
        try:
            _, self._etag = await self._rtdb.put_etag(
                self.path, self._node(), self._etag
            )
        except ConflictError:
            _logger.warning("claim on %s lost to another writer", self.rid)

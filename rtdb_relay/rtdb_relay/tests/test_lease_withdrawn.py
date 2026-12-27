# Copyright (c) 2026 Krzysztof Rudnicki. MIT License.
"""A client withdrawing a request around the claim: it runs at most once."""

from __future__ import annotations

import asyncio
from typing import TYPE_CHECKING, Any

import pytest

from rtdb_relay.lease import Lease
from rtdb_relay.rtdb import ConflictError, RtdbError
from rtdb_relay.server import RequestServer
from rtdb_relay.tests._fake_rtdb import ROOT, FakeRtdb

if TYPE_CHECKING:
    from collections.abc import Awaitable, Callable

    import httpx

    from rtdb_relay.rtdb import Rtdb

RID = "01J0000000000000000000000R"
NODE = f"requests/{RID}"
CLAIM = f"{NODE}/claim"
REQ = {"kind": "echo", "dev": "d1", "created": 1, "sent_at": 1, "body": {}}


def _fake(*, sealed: bool = True) -> FakeRtdb:
    fake = FakeRtdb(sealed=sealed)
    fake.set(f"{ROOT}/{NODE}/req", REQ)
    return fake


def _run(fake: FakeRtdb, go: Callable[[Rtdb], Awaitable[None]]) -> None:
    async def main() -> None:
        db = fake.rtdb()
        await go(db)
        await db.aclose()

    asyncio.run(main())


def _lease(db: Rtdb, worker: str = "pc") -> Lease:
    return Lease(db, RID, worker, lambda: 1.0)


def _hook(
    fake: FakeRtdb, method: str, path: str, act: Callable[[], None]
) -> None:
    """Run ``act`` once, just before the database serves ``method path``."""
    handle = fake.handle
    done: list[bool] = []

    async def hooked(request: httpx.Request) -> httpx.Response:
        if (
            not done
            and request.method == method
            and request.url.path.endswith(f"/{path}.json")
        ):
            done.append(True)
            act()
        return await handle(request)

    fake.handle = hooked  # type: ignore[method-assign]


@pytest.mark.parametrize("sealed", [True, False])
def test_delete_before_claim_does_not_run(*, sealed: bool) -> None:
    fake = _fake(sealed=sealed)
    ran: list[object] = []

    async def echo(body: dict[str, Any]) -> dict[str, Any]:
        ran.append(body)
        return {}

    async def go(db: Rtdb) -> None:
        srv = RequestServer(db, "pc", {"echo": echo}, now=lambda: 1.0)
        node = await srv._raw.get(NODE)
        assert isinstance(node, dict)
        _, etag = await db.get_etag(NODE)
        await db.delete(NODE, if_match=etag)  # the PC has already read it
        assert await srv.answer(RID, node) is None

    _run(fake, go)
    assert ran == []
    assert fake.raw_get(f"{ROOT}/{NODE}") is None  # no orphan claim


def test_delete_between_the_claim_read_and_write_does_not_run() -> None:
    fake = _fake()
    _hook(fake, "PUT", CLAIM, lambda: fake.raw_set(f"{ROOT}/{NODE}", None))

    async def go(db: Rtdb) -> None:
        assert not await _lease(db).take()

    _run(fake, go)
    assert fake.raw_get(f"{ROOT}/{NODE}") is None


@pytest.mark.parametrize("sealed", [True, False])
def test_claim_before_delete_makes_the_delete_fail(*, sealed: bool) -> None:
    fake = _fake(sealed=sealed)

    async def go(db: Rtdb) -> None:
        _, etag = await db.get_etag(NODE)  # the client, before withdrawing
        assert await _lease(db).take()
        with pytest.raises(ConflictError):
            await db.delete(NODE, if_match=etag)

    _run(fake, go)
    assert fake.raw_get(f"{ROOT}/{NODE}/req") is not None


@pytest.mark.parametrize("previous", [None, {"by": "pc", "lease_until": 9e15}])
def test_failed_read_back_does_not_run_and_stays_claimable(
    previous: dict[str, Any] | None,
) -> None:
    fake = _fake()
    fake.set(f"{ROOT}/{CLAIM}", previous)
    fake.raise_on.add(("GET", f"/{NODE}/req"))

    async def go(db: Rtdb) -> None:
        assert not await _lease(db).take()
        assert fake.raw_get(f"{ROOT}/{CLAIM}") is None  # the client may withdraw
        fake.raise_on.clear()
        assert await _lease(db, "other").take()

    _run(fake, go)


@pytest.mark.parametrize("method", ["GET", "DELETE"])
def test_failed_release_still_refuses_and_the_worker_can_resume(
    method: str,
) -> None:
    fake = _fake()
    fake.raise_on.add(("GET", f"/{NODE}/req"))
    # The network drops after the claim is written.
    _hook(fake, "GET", f"{NODE}/req", lambda: fake.raise_on.add((method, f"/{CLAIM}")))

    async def go(db: Rtdb) -> None:
        assert not await _lease(db).take()
        assert fake.get(f"{ROOT}/{CLAIM}")["by"] == "pc"
        fake.raise_on.clear()
        resumed = _lease(db)
        assert await resumed.take()
        assert resumed.attempt == 2

    _run(fake, go)


def test_release_leaves_a_claim_that_is_no_longer_its_own() -> None:
    fake = _fake()
    theirs = {"by": "other", "lease_until": 9e15}

    def take_over() -> None:
        fake.raw_set(f"{ROOT}/{NODE}", {"claim": theirs})

    _hook(fake, "GET", f"{NODE}/req", take_over)

    async def go(db: Rtdb) -> None:
        assert not await _lease(db).take()

    _run(fake, go)
    assert fake.raw_get(f"{ROOT}/{CLAIM}") == theirs


def test_a_won_claim_costs_one_shallow_read() -> None:
    fake = _fake()

    async def go(db: Rtdb) -> None:
        assert await _lease(db).take()

    _run(fake, go)
    assert fake.log == [
        ("GET", f"/{CLAIM}"),
        ("PUT", f"/{CLAIM}"),
        ("GET", f"/{NODE}/req"),
    ]


def test_an_unreachable_claim_still_raises() -> None:
    fake = _fake()
    fake.raise_on.add(("GET", f"/{CLAIM}"))

    async def go(db: Rtdb) -> None:
        with pytest.raises(RtdbError):
            await _lease(db).take()

    _run(fake, go)

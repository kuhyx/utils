# Copyright (c) 2026 Krzysztof Rudnicki. MIT License.
"""The bridge: what reaches the loopback server, and what never does."""

from __future__ import annotations

import asyncio
import base64
import gzip
import json
from typing import TYPE_CHECKING, Any

import httpx
import pytest

from rtdb_relay import http_bridge
from rtdb_relay.http_bridge import Bridge, Target, layout_of, parse
from rtdb_relay.server import RequestError, RequestServer
from rtdb_relay.tests._fake_rtdb import FakeRtdb

if TYPE_CHECKING:
    from pathlib import Path

NOW = 1_800_000_000.0
BASE = "http://127.0.0.1:47433"
RID = "01J0000000000000000000000R"


def _body(path: str = "/api/jobs", **more: Any) -> dict[str, Any]:
    return {"method": "GET", "path": path, "sent_at": NOW * 1000, **more}


class _Server:
    """The loopback server; ``down`` refuses that many connections first."""

    def __init__(self, down: int = 0, reply: bytes = b'{"ok":1}') -> None:
        self.down, self.reply = down, reply
        self.seen: list[httpx.Request] = []

    def answer(self, request: httpx.Request) -> httpx.Response:
        if self.down:
            self.down -= 1
            msg = "refused"
            raise httpx.ConnectError(msg)
        self.seen.append(request)
        kind = {"content-type": "application/json"}
        return httpx.Response(200, content=self.reply, headers=kind)

    def bridge(self, target: Target | None = None) -> Bridge:
        async def no_wait(_: float) -> None:
            await asyncio.sleep(0)

        client = httpx.AsyncClient(transport=httpx.MockTransport(self.answer))
        return Bridge(target or Target(BASE), client, lambda: NOW, no_wait)


def _handle(bridge: Bridge, body: dict[str, Any]) -> dict[str, Any]:
    return asyncio.run(bridge.handle(body))


def test_forwards_and_packs_the_answer() -> None:
    server = _Server()
    target = Target(BASE, headers={"x-pyg-phone": "1"})
    body = _body(method="POST", query={"since": 3}, body='{"a":1}')
    out = _handle(server.bridge(target), body)
    assert out["status"] == 200
    assert out["type"] == "application/json"
    assert json.loads(gzip.decompress(base64.b64decode(out["gz"]))) == {"ok": 1}
    sent = server.seen[0]
    assert str(sent.url) == f"{BASE}/api/jobs?since=3"
    assert sent.headers["x-pyg-phone"] == "1"
    assert sent.headers["content-type"] == "application/json"
    assert sent.content == b'{"a":1}'


@pytest.mark.parametrize(
    "body",
    [
        _body("/other"),
        _body("/api/../etc"),
        _body("/api/%2e%2e/x"),
        _body("//evil.example/api/"),
        _body("@evil.example/api/"),
        _body(method="DELETE"),
        _body(query="x"),
        _body(body=3),
        _body(path=None),
    ],
)
def test_refuses_what_the_phone_may_not_ask(body: dict[str, Any]) -> None:
    server = _Server()
    with pytest.raises(RequestError) as err:
        _handle(server.bridge(), body)
    assert err.value.code == "forbidden"
    assert server.seen == []


@pytest.mark.parametrize("sent", [None, "now", (NOW - 121) * 1000, (NOW + 121) * 1000])
def test_refuses_an_old_request(sent: object) -> None:
    server = _Server()
    with pytest.raises(RequestError) as err:
        _handle(server.bridge(), _body(sent_at=sent))
    assert err.value.code == "stale"
    assert server.seen == []


@pytest.mark.parametrize(
    "base", ["http://192.168.1.43:80", "https://127.0.0.1", "http://127.0.0.1:1/x"]
)
def test_only_a_server_on_this_pc(base: str) -> None:
    with pytest.raises(ValueError, match="not a server on this PC"):
        Target(base)


def test_starts_a_stopped_server_once(tmp_path: Any) -> None:
    mark = tmp_path / "starts"
    server = _Server(down=4)
    target = Target(BASE, start=("sh", "-c", f"echo x >> {mark}"))

    async def go() -> None:
        await server.bridge(target).handle(_body())
        for _ in range(100):
            if mark.exists():
                return
            await asyncio.sleep(0.02)

    asyncio.run(go())
    assert mark.read_text() == "x\n"
    assert len(server.seen) == 1


@pytest.mark.parametrize("start", [(), ("true",), ("/no/such/program",)])
def test_a_server_that_stays_down_is_an_error(start: tuple[str, ...]) -> None:
    server = _Server(down=10_000)
    with pytest.raises(RequestError) as err:
        _handle(server.bridge(Target(BASE, start=start)), _body())
    assert err.value.code == "server_down"


def test_a_broken_answer_is_not_sent_again() -> None:
    calls = []

    def answer(request: httpx.Request) -> httpx.Response:
        calls.append(request)
        msg = "gone"
        raise httpx.ReadError(msg)

    client = httpx.AsyncClient(transport=httpx.MockTransport(answer))
    with pytest.raises(RequestError) as err:
        _handle(Bridge(Target(BASE), client, lambda: NOW), _body())
    assert err.value.code == "broken"
    assert len(calls) == 1


def test_too_big(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(http_bridge, "MAX_BYTES", 3)
    with pytest.raises(RequestError) as err:
        _handle(_Server().bridge(), _body())
    assert err.value.code == "too_big"


def test_a_request_without_the_passphrase_never_reaches_the_server() -> None:
    fake, server = FakeRtdb(), _Server()
    req = {"kind": "http", "dev": "x", "created": 1, "sent_at": 1, "body": _body()}

    async def go() -> dict[str, Any] | None:
        db = fake.rtdb()
        raw = db.at(db.root)
        await raw.put(f"requests/{RID}/req", req)
        node = await raw.get(f"requests/{RID}")
        out = await RequestServer(
            db, "pc", {"http": server.bridge().handle}, now=lambda: NOW
        ).answer(RID, node)
        await db.aclose()
        return out

    out = asyncio.run(go())
    assert out is not None
    assert out["code"] == "unsealed"
    assert server.seen == []


def test_command_line() -> None:
    line = f"--app a --root a/v1 --base {BASE} --header x-p:1 -- run --serve"
    app, root, target = parse(line.split())
    assert (app, root) == ("a", "a/v1")
    assert target == Target(BASE, "/api/", {"x-p": "1"}, ("run", "--serve"))
    with pytest.raises(SystemExit):
        parse(f"--app a --root a/v1 --base {BASE} --header nope".split())


def test_a_secret_header_comes_from_a_file(tmp_path: Path) -> None:
    key = tmp_path / "key"
    line = f"--app a --root a/v1 --base {BASE} --header-file x-key:{key}"
    with pytest.raises(SystemExit):  # no file: not a bridge without the key
        parse(line.split())
    key.write_text("\n")
    with pytest.raises(SystemExit):
        parse(line.split())
    key.write_text("0123abc\n")
    assert parse(line.split())[2].headers == {"x-key": "0123abc"}
    with pytest.raises(SystemExit):
        parse(f"--app a --root a/v1 --base {BASE} --header-file nope".split())


def test_layout_seals_requests_and_results() -> None:
    e2e, layout = layout_of("pacmangui/v1")
    assert layout.root == e2e.prefix == "pacmangui/v1-e2e"
    for leaf in ("req", "result"):
        assert layout.classify(["requests", RID, leaf]).kind == "unit"
    assert layout.classify(["requests", RID, "claim"]).kind == "clear"

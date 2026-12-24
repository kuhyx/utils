# Copyright (c) 2026 Krzysztof Rudnicki. MIT License.
"""Let a phone app use one HTTP server that listens only on this PC.

No port opens. The app writes a sealed ``http`` request ``{"method", "path",
"query", "body", "sent_at"}`` to the relay; this worker sends it to the
loopback server and seals the answer ``{"status", "type", "gz"}`` (``gz`` is
base64 of the gzipped bytes). Only the owner's signed-in account can write to
the database, and only a holder of the sync passphrase can seal a request, so
anything else is refused before it reaches the server.

    python -m rtdb_relay.http_bridge --app pacman_gui --root pacmangui/v1 \
        --base http://127.0.0.1:47433 --header-file x-pyg-phone-key:KEYFILE \
        -- pacman-yay-gui --no-window

The command after ``--`` starts the server when nothing listens on its port.
A secret header comes from a file: other users can read a command line.
"""

from __future__ import annotations

import argparse
import asyncio
import base64
from dataclasses import dataclass, field
import gzip
import logging
from pathlib import Path
import re
import time
from typing import TYPE_CHECKING, Any, Final
from urllib.parse import urlsplit

from crdt_sync import E2eLayout
import httpx

from rtdb_relay.layout import Layout
from rtdb_relay.seal import Sealer
from rtdb_relay.server import RequestError, RequestServer
from rtdb_relay.signin import Endpoint, connect, passphrase
from rtdb_relay.unlock import unlock

if TYPE_CHECKING:
    from collections.abc import Awaitable, Callable, Sequence

    from crdt_sync import Argon2Params

LOOPBACK: Final = frozenset({"127.0.0.1", "localhost", "::1"})
METHODS: Final = frozenset({"GET", "POST"})
# Plain names only: no "..", no percent codes, no second host.
PATH: Final = re.compile(r"(?:/(?!\.{1,2}(?:/|$))[A-Za-z0-9._~@:+-]+)+")
STALE_S: Final = 120.0  # an older request must never act later
START_S: Final = 30.0
ANSWER_S: Final = 170.0
RETRY_S: Final = 15.0
MAX_BYTES: Final = 6_000_000  # sealed and base64: under the 10 MB of one value
log = logging.getLogger("rtdb_relay.http_bridge")


@dataclass(frozen=True)
class Target:
    """The loopback server, and what the phone may ask of it."""

    base: str
    prefix: str = "/api/"
    headers: dict[str, str] = field(default_factory=dict)
    start: tuple[str, ...] = ()

    def __post_init__(self) -> None:
        """Refuse any server that is not on this PC."""
        url = urlsplit(self.base)
        if url.scheme != "http" or url.hostname not in LOOPBACK or url.path:
            msg = f"not a server on this PC: {self.base}"
            raise ValueError(msg)


def broken(err: httpx.HTTPError) -> RequestError:
    """No whole answer. It may have run, so it is never sent again."""
    code = "broken"
    msg = f"the server on the PC broke off ({type(err).__name__})"
    return RequestError(code, msg)


class Bridge:
    """Answers ``http`` requests with what the loopback server says."""

    def __init__(
        self,
        target: Target,
        client: httpx.AsyncClient | None = None,
        now: Callable[[], float] = time.time,
        sleep: Callable[[float], Awaitable[None]] = asyncio.sleep,
    ) -> None:
        """Forward to ``target``; the tests give the rest."""
        self.target, self._now, self._sleep = target, now, sleep
        # trust_env off: a proxy in the environment must not see this.
        self._http = client or httpx.AsyncClient(timeout=ANSWER_S, trust_env=False)
        self._starting = asyncio.Lock()

    async def handle(self, body: dict[str, Any]) -> dict[str, Any]:
        """Serve one request; :class:`RequestError` says why not."""
        request = self._checked(body)
        try:
            answer = await self._http.send(request)
        except httpx.ConnectError:
            answer = await self._after_start(request)
        except httpx.HTTPError as err:
            raise broken(err) from err
        if len(answer.content) > MAX_BYTES:
            code = "too_big"
            raise RequestError(code, "the answer is too big for the phone")
        return {
            "status": answer.status_code,
            "type": answer.headers.get("content-type", ""),
            "gz": base64.b64encode(gzip.compress(answer.content, 6)).decode("ascii"),
        }

    def _checked(self, body: dict[str, Any]) -> httpx.Request:
        method, path = body.get("method"), body.get("path")
        query, text = body.get("query") or {}, body.get("body")
        sent = body.get("sent_at")
        if (
            not isinstance(sent, int | float)
            or abs(self._now() - sent / 1000) > STALE_S
        ):
            code = "stale"
            raise RequestError(code, "this request is too old, or a clock is wrong")
        if (
            method not in METHODS
            or not isinstance(path, str)
            or not PATH.fullmatch(path)
            or not path.startswith(self.target.prefix)
            or not isinstance(query, dict)
            or not isinstance(text, str | None)
        ):
            code = "forbidden"
            raise RequestError(code, "the phone may not ask for this")
        headers = dict(self.target.headers)
        if text is not None:
            headers["content-type"] = "application/json"
        return self._http.build_request(
            method,
            self.target.base + path,
            params={str(k): str(v) for k, v in query.items()} or None,
            content=text,
            headers=headers,
        )

    async def _after_start(self, request: httpx.Request) -> httpx.Response:
        """Start the server and send again; nothing listened, so nothing ran."""
        code = "server_down"
        async with self._starting:
            waited = 0.0
            started = False
            while True:
                try:
                    return await self._http.send(request)
                except httpx.ConnectError as err:
                    if not self.target.start or waited >= START_S:
                        msg = "the server on the PC does not run"
                        raise RequestError(code, msg, retry=True) from err
                except httpx.HTTPError as err:
                    raise broken(err) from err
                if not started:
                    started = True
                    await self._start()
                await self._sleep(0.5)
                waited += 0.5

    async def _start(self) -> None:
        log.info("starting the server")
        try:
            await asyncio.create_subprocess_exec(
                *self.target.start,
                stdin=asyncio.subprocess.DEVNULL,
                start_new_session=True,
            )
        except OSError as err:
            code = "server_down"
            msg = f"the server on the PC cannot start ({err.strerror})"
            raise RequestError(code, msg) from err


def layout_of(base: str) -> tuple[E2eLayout, Layout]:
    """The nodes the bridge and the app use under ``base``."""
    e2e = E2eLayout.of(base)
    return e2e, Layout(
        root=e2e.prefix,
        clear=("requests/*/claim",),
        units={
            "requests/*/req": frozenset({"created"}),
            "requests/*/result": frozenset({"at"}),
            "presence/workers/*": frozenset({"beat"}),
        },
    )


async def serve(
    endpoint: Endpoint,
    secret: str,
    root: str,
    bridge: Bridge,
    argon: Argon2Params | None = None,
) -> None:
    """Answer the app until something fails."""
    e2e, layout = layout_of(root)
    raw = endpoint.client()
    try:
        key = await unlock(raw, secret, e2e, argon)
    finally:
        await raw.aclose()
    rtdb = endpoint.client(layout.root, Sealer(key.cipher(), layout))
    try:
        # A request from before this start must never act now.
        await rtdb.delete("requests")
        log.info("connected")
        await RequestServer(rtdb, "pc", {"http": bridge.handle}).run()
    finally:
        await rtdb.aclose()


async def run(
    app: str,
    root: str,
    target: Target,
    sleep: Callable[[float], Awaitable[None]] = asyncio.sleep,
) -> None:
    """Serve; after a failure say why and start again."""
    bridge = Bridge(target)
    while True:
        try:
            await serve(connect(app), passphrase(), root, bridge)
        except Exception as err:  # noqa: BLE001 - no failure may end the worker
            log.warning("not connected: %s", str(err) or type(err).__name__)
        await sleep(RETRY_S)


def parse(argv: Sequence[str] | None = None) -> tuple[str, str, Target]:
    """Read the command line."""
    parser = argparse.ArgumentParser(prog="rtdb_relay.http_bridge")
    parser.add_argument("--app", required=True, help="folder in ~/.config")
    parser.add_argument("--root", required=True, help="e.g. pacmangui/v1")
    parser.add_argument("--base", required=True, help="http://127.0.0.1:PORT")
    parser.add_argument("--prefix", default="/api/", help="paths the phone may ask")
    parser.add_argument("--header", action="append", default=[], metavar="NAME:VALUE")
    parser.add_argument(
        "--header-file", action="append", default=[], metavar="NAME:PATH"
    )
    parser.add_argument("start", nargs="*", help="command that starts the server")
    args = parser.parse_args(argv)
    headers = {}
    for line in args.header:
        name, colon, value = line.partition(":")
        if not (name and colon):
            parser.error(f"--header wants NAME:VALUE, not {line!r}")
        headers[name] = value.strip()
    for line in args.header_file:
        name, _, path = line.partition(":")
        if not (name and path):
            parser.error(f"--header-file wants NAME:PATH, not {line!r}")
        try:
            headers[name] = Path(path).read_text(encoding="ascii").strip()
        except (OSError, UnicodeDecodeError) as err:
            parser.error(f"--header-file: cannot read {path}: {type(err).__name__}")
        if not headers[name]:
            parser.error(f"--header-file: {path} is empty")
    target = Target(args.base, args.prefix, headers, tuple(args.start))
    return args.app, args.root, target


def main() -> None:
    """Run the worker."""
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
    logging.getLogger("httpx").setLevel(logging.WARNING)  # its URLs hold the token
    asyncio.run(run(*parse()))


if __name__ == "__main__":
    main()

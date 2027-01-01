"""Serve staged apps under /apps/ the way the live Caddy does, for the smoke test."""

from __future__ import annotations

import argparse
import http.server
import threading
from functools import partial
from pathlib import Path

from site_app.dart_twin import hand_over
from site_app.headers import CSP

TYPES = {
    ".js": "text/javascript",
    ".mjs": "text/javascript",
    ".wasm": "application/wasm",
    ".json": "application/json",
    ".webmanifest": "application/manifest+json",
    ".pck": "application/octet-stream",
}


class Handler(http.server.SimpleHTTPRequestHandler):
    """Static files below /apps/, with the live headers."""

    extensions_map = {**http.server.SimpleHTTPRequestHandler.extensions_map, **TYPES}

    def translate_path(self, path: str) -> str:
        """Map /apps/<x> onto the served directory; anything else misses."""
        if not path.startswith("/apps/"):
            return str(Path(self.directory) / "__outside__")
        return super().translate_path(path.removeprefix("/apps"))

    def end_headers(self) -> None:
        """Add the live policy to each response."""
        self.send_header("Content-Security-Policy", CSP)
        self.send_header("Cache-Control", "no-cache")
        super().end_headers()

    def log_message(self, *_args: object) -> None:
        """Stay quiet."""


def start(root: Path, port: int = 0) -> http.server.ThreadingHTTPServer:
    """Serve `root` as /apps/ on loopback in a daemon thread."""
    server = http.server.ThreadingHTTPServer(
        ("127.0.0.1", port), partial(Handler, directory=str(root))
    )
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


if __name__ == "__main__":  # pragma: no cover - manual use
    hand_over("serve")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path, help="directory that holds <name>/index.html")
    parser.add_argument("--port", type=int, default=8099)
    args = parser.parse_args()
    running = start(args.root.resolve(), args.port)
    print(f"http://127.0.0.1:{running.server_address[1]}/apps/")
    threading.Event().wait()

"""Build a repo's browser app, check it, and put it on kuhy.duckdns.org/apps.

    python3 ~/src/utils/site_app/publish.py [--repo PATH] [--only NAME]
        [--no-build] [--fresh] [--check] [--debug-apk] [--shots DIR]

Steps: run the `build` command of each [site_app] table (env SITE_APP=1,
SITE_NAME, SITE_BASE=/apps/<name>/), copy `dist` aside, put sandbox.js first in
every page, scan for private strings (scan.py), fold styles and scripts into the
page (one_response.py), load it on a desktop and a phone viewport (smoke.py),
then swap it into the served directory in one rename. An app with a
[site_app.android] table goes on the app store as an Android app too
(android.py). --check stops before both, but packs the APK. A `phone_only` app
never goes on the site. Exit 0 published or passed, 1 refused.
"""

from __future__ import annotations

import argparse
import atexit
import fcntl
import gzip
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.request
import zlib
from collections.abc import Iterator
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager, nullcontext
from datetime import UTC, datetime
from functools import cache
from http.server import ThreadingHTTPServer
from pathlib import Path
from typing import Any

if __package__ in (None, ""):  # pragma: no cover - plain-script import path
    sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from repo_contract.site_app import ConfigError, SiteApp, load
from site_app import android, fonts, one_response, reuse, scan, serve
from site_app.dart_twin import hand_over
from site_app.headers import CSP

HERE = Path(__file__).resolve().parent
LIVE = Path(os.environ.get("SITE_APPS_DIR", Path.home() / "services/personal-website-serve/apps"))
URL = os.environ.get("SITE_APPS_URL", "https://kuhy.duckdns.org/apps")
HEAD = re.compile(r"<head(?:\s[^>]*)?>", re.IGNORECASE)
ICON = re.compile(r"<link\b[^>]*\brel=[\"']?(?:shortcut )?icon\b", re.IGNORECASE)
SITE_ICON = "/logo/favicon.svg"
SHIM = one_response.SHIM
SHARED = "shared"
SHOT = "_shot.webp"
SQUEEZE = {".js", ".mjs", ".wasm", ".json", ".css", ".html", ".svg", ".pck", ".data", ".ttf", ".otf", ".frag", ".bin"}
SQUEEZE_MIN = 1024
SMALL = 1 << 20
BUILDS_AT_ONCE = 3
BOARD_SHIMS = Path.home() / ".cache/todoImplementer/shims"
HEAVY = ("pubspec.yaml", "project.godot")
PORTS = range(20000, 30000)  # below the ports the kernel hands out by itself
CHECKERS = ("publish.py", "one_response.py", "smoke.py", "sandbox.js", "serve.py", "headers.py", "fonts.py")


class Refused(RuntimeError):
    """The app may not be published; the message says why."""


@contextmanager
def locked(name: str) -> Iterator[None]:
    """One holder at a time across all sessions: the catalog and the fonts are shared."""
    LIVE.mkdir(parents=True, exist_ok=True)
    with (LIVE / f".{name}.lock").open("w") as handle:
        fcntl.flock(handle, fcntl.LOCK_EX)
        yield


@contextmanager
def build_slot(poll: float = 0.3) -> Iterator[None]:
    """One of BUILDS_AT_ONCE places across all sessions: a Flutter build takes 2 to 3 GB."""
    LIVE.mkdir(parents=True, exist_ok=True)
    while True:
        for number in range(BUILDS_AT_ONCE):
            with (LIVE / f".build{number or ''}.lock").open("w") as handle:
                try:
                    fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
                except BlockingIOError:
                    continue
                yield
                return
        time.sleep(poll)


def board_queues() -> bool:
    """`flutter` is the board's shim: each build then waits in the board's queue, which looks after the memory itself.

    A place of ours on top would be held by builds that only wait there, and all others could not even line up.
    """
    return Path(shutil.which("flutter") or "/").parent == BOARD_SHIMS


@cache
def queue_place() -> str:
    """The file in which the board's queue keeps this run's place, so a repo of several builds waits there once."""
    handle, name = tempfile.mkstemp(prefix="site-app-place-")
    os.close(handle)
    atexit.register(Path(name).unlink, missing_ok=True)
    return name


def heavy(repo: Path) -> bool:
    """A Flutter or Godot project at the root or one folder down. Any other build takes seconds and need not queue."""
    return any(any(repo.glob(pattern)) for name in HEAVY for pattern in (name, f"*/{name}"))


def build(repo: Path, app: SiteApp, *, fresh: bool = False) -> Path:
    """Run the app's build command, unless its last build still fits, and return the output directory."""
    inputs = reuse.key(repo, app)
    if not fresh and reuse.fresh(repo, app, inputs):
        print(f"{app.name}: nothing changed since the last build, using it (--fresh builds anyway)")
        return repo / app.dist
    env = {
        **os.environ,
        "SITE_APP": "1",
        "SITE_NAME": app.name,
        "SITE_BASE": f"/apps/{app.name}/",
    }
    if queued := board_queues():
        env.setdefault("TODOIMPL_BUILD_PLACE", queue_place())
    with build_slot() if heavy(repo) and not queued else nullcontext():
        done = subprocess.run(["bash", "-c", app.build], cwd=repo, env=env, check=False)
    if done.returncode:
        raise Refused(f"build failed with exit {done.returncode}: {app.build}")
    if reuse.key(repo, app) == inputs:  # an edit during the build: nobody can say what it holds
        reuse.record(repo, app, inputs)
    return repo / app.dist


def inject(root: Path, name: str) -> int:
    """Put the storage sandbox first in the head of every page under `root`, and the site's icon where there is none."""
    shutil.copyfile(HERE / "sandbox.js", root / SHIM)
    shim = f'<script src="/apps/{name}/{SHIM}"></script>'
    pages = 0
    for page in root.rglob("*.html"):
        text = page.read_text(encoding="utf-8")
        tag = shim if ICON.search(text) else f'{shim}<link rel="icon" href="{SITE_ICON}">'
        new, count = HEAD.subn(lambda m: m.group() + tag, text, count=1)
        if not count:
            raise Refused(f"{page.relative_to(root)} has no <head> to put the sandbox in")
        page.write_text(new, encoding="utf-8")
        pages += 1
    return pages


def stage(dist: Path, app: SiteApp, into: Path) -> Path:
    """Copy a build to `into`/<name>, sandboxed and scanned."""
    if not (dist / "index.html").is_file():
        raise Refused(f"no index.html in {dist}")
    root = into / app.name
    shutil.copytree(dist, root, symlinks=True)
    inject(root, app.name)
    hits = scan.scan_tree(root, app.allow)
    if hits:
        shown = "\n  ".join(str(hit) for hit in hits[: scan.MAX_HITS * 4])
        raise Refused(f"private strings in the build:\n  {shown}")
    return root


def share(root: Path, into: Path) -> None:
    """Fill /apps/shared/ with the fonts this build may ask for, and stage it next to the app."""
    shared = LIVE / SHARED
    with locked("shared"):
        shared.mkdir(parents=True, exist_ok=True)
        fonts.mirror(root, shared / "fonts")
    (into / SHARED).symlink_to(shared)


def serve_same_port(into: Path, name: str) -> ThreadingHTTPServer:
    """Serve on the app's own port, or on a free one when it is taken.

    The PC-wide build queue keeps a waiting command's place only for the same
    command run again: with a new port each time, the smoke test never got in.
    """
    try:
        return serve.start(into, PORTS.start + zlib.crc32(name.encode()) % len(PORTS))
    except OSError:
        return serve.start(into)


def smoke(into: Path, app: SiteApp, shots: Path) -> dict[str, Any]:
    """Load the staged app in headless Chromium."""
    server = serve_same_port(into, app.name)
    url = f"http://127.0.0.1:{server.server_address[1]}/apps/{app.name}/"
    try:
        done = subprocess.run(
            ["uv", "run", "-q", "--script", str(HERE / "smoke.py"), url]
            + ["--name", app.name, "--shots", str(shots)],
            capture_output=True,
            text=True,
            check=False,
        )
    finally:
        server.shutdown()
        server.server_close()
    if done.returncode:
        raise Refused(f"smoke test failed:\n{done.stdout}{done.stderr[-2000:]}")
    return json.loads(done.stdout)


def squeeze(root: Path) -> None:
    """Write .br and .gz next to each file they shrink; Caddy sends those as they are."""
    with ThreadPoolExecutor() as pool:
        list(pool.map(_squeeze_one, [p for p in root.rglob("*") if p.is_file() and p.suffix in SQUEEZE]))


def _squeeze_one(path: Path) -> None:
    """The packed copies of one file."""
    raw = path.read_bytes()
    if len(raw) < SQUEEZE_MIN:
        return
    packed = gzip.compress(raw, 9, mtime=0)
    if len(packed) > len(raw) * 0.95:
        return
    path.with_name(path.name + ".gz").write_bytes(packed)
    quality = "11" if len(raw) < SMALL else "9"  # 11 saves a tenth, but takes seconds per megabyte
    subprocess.run(["brotli", "-q", quality, "-f", "-k", str(path)], check=True)


def commit_of(repo: Path) -> str:
    """The short commit the build came from, `+` when the tree was dirty."""
    git = ["git", "-C", str(repo)]
    head = subprocess.run([*git, "rev-parse", "--short", "HEAD"], capture_output=True, text=True, check=False)
    dirty = subprocess.run([*git, "status", "--porcelain"], capture_output=True, text=True, check=False)
    return head.stdout.strip() + ("+" if dirty.stdout.strip() else "")


def swap(root: Path, app: SiteApp, repo: Path, verdict: dict[str, Any]) -> None:
    """Move the staged app into place and update catalog.json."""
    with locked("catalog"):
        target, old = LIVE / app.name, LIVE / f".old-{app.name}"
        incoming = LIVE / f".new-{app.name}"
        for leftover in (old, incoming):
            shutil.rmtree(leftover, ignore_errors=True)
        shutil.copytree(root, incoming)
        if target.exists():
            target.rename(old)
        incoming.rename(target)
        shutil.rmtree(old, ignore_errors=True)
        path = LIVE / "catalog.json"
        apps = json.loads(path.read_text(encoding="utf-8")) if path.is_file() else []
        entry = {
            "name": app.name,
            "title": app.title,
            "summary": app.summary,
            "kind": app.kind,
            "limits": app.limits,
            "shot": f"/apps/{app.name}/{SHOT}",
            "loadMb": verdict["phone"]["loaded_mb"],
            "commit": commit_of(repo),
            "published": datetime.now(UTC).isoformat(timespec="seconds"),
        }
        apps = sorted([a for a in apps if a["name"] != app.name] + [entry], key=lambda a: a["title"].lower())
        fresh = path.with_suffix(".tmp")
        fresh.write_text(json.dumps(apps, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
        fresh.replace(path)


def verify_live(app: SiteApp) -> None:
    """The public URL must answer with this app and the strict policy."""
    with urllib.request.urlopen(f"{URL}/{app.name}/", timeout=20) as reply:  # noqa: S310 - fixed https URL
        body, policy = reply.read().decode(), reply.headers.get("Content-Security-Policy")
    if f"/apps/{app.name}/{SHIM}" not in body:
        raise Refused(f"{URL}/{app.name}/ does not serve this build")
    if policy != CSP:
        raise Refused(f"live Content-Security-Policy is {policy!r}, not the one in headers.py")


def run(repo: Path, app: SiteApp, args: argparse.Namespace) -> None:
    """Take one app from source to live."""
    dist = repo / app.dist if args.no_build else build(repo, app, fresh=args.fresh)
    unshelved: android.Failed | None = None
    with tempfile.TemporaryDirectory(prefix="site-app-") as tmp:
        root = stage(dist, app, Path(tmp))
        share(root, Path(tmp))
        first = one_response.fold(root, app.name)["index.html"]
        over = "" if first <= one_response.BUDGET else f", over the {one_response.BUDGET} that fit one round trip"
        print(f"{app.name}: the first answer is {first} bytes{over}")
        card = args.shots / f"{app.name}-card.webp"
        proof = reuse.proof(dist, [HERE / name for name in CHECKERS])
        verdict = None if args.fresh else reuse.verdict(repo, app, proof, card)
        if verdict is None:
            verdict = smoke(Path(tmp), app, args.shots)
            reuse.record_pass(repo, app, proof, card, verdict)
        else:
            print(f"{app.name}: this build passed the browser check already")
        if app.android and args.check:
            packed = android.pack(repo, app, root, code=1, version="check", debug=args.debug_apk)
            print(f"{app.name}: {packed}")
        elif app.android:
            try:
                print(f"{app.name}: {android.shelve(repo, app, root)}")
            except android.Failed as exc:  # the site must not wait for the store
                unshelved = exc
        live = not (args.check or app.phone_only)
        if live:
            shutil.copyfile(card, root / SHOT)
            squeeze(root)
            swap(root, app, repo, verdict)
    if live:
        verify_live(app)
    word = f"live at {URL}/{app.name}/" if live else "passed"
    print(f"{app.name}: {word} (phone loads {verdict['phone']['loaded_mb']} MB)")
    if unshelved:
        raise unshelved


def main(argv: list[str] | None = None) -> int:
    """Publish every app of the repo; keep going past a refused one."""
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    parser.add_argument("--repo", type=Path, default=Path.cwd())
    parser.add_argument("--only")
    parser.add_argument("--no-build", action="store_true")
    parser.add_argument("--fresh", action="store_true", help="build even when nothing changed")
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--debug-apk", action="store_true", help="with --check: an APK that chrome://inspect can open")
    parser.add_argument("--shots", type=Path, default=Path.home() / ".cache/site-apps/shots")
    args = parser.parse_args(argv)
    repo = args.repo.resolve()
    try:
        config = load(repo)
    except ConfigError as exc:
        print(f"[site_app]: {exc}", file=sys.stderr)
        return 1
    if config is None:
        print(f"{repo.name}: no [site_app] table in repo-contract.toml", file=sys.stderr)
        return 1
    if config.skip:
        print(f"{repo.name}: skipped, {config.skip}")
        return 0
    failed = 0
    for app in config.apps:
        if args.only in (None, app.name):
            try:
                run(repo, app, args)
            except (Refused, android.Failed) as exc:
                print(f"{app.name}: REFUSED: {exc}", file=sys.stderr)
                failed = 1
    return failed


if __name__ == "__main__":
    hand_over("publish")
    sys.exit(main())

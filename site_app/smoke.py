# /// script
# requires-python = ">=3.12"
# dependencies = ["playwright==1.66.1", "pillow==13.0.0"]
# ///
"""Load one app on a desktop and a phone viewport and fail on anything broken.

    uv run --script site_app/smoke.py <url> --name <slug> [--shots DIR]

Per viewport: the page answers 200, paints something, throws nothing, asks no
other host for anything, is not wider than the screen, and stores only under
its own "app:<slug>:" names. Prints one JSON object; exit 0 pass, 1 fail.
"""

from __future__ import annotations

import argparse
import io
import json
import os
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from typing import Any

if __name__ == "__main__":
    sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
    from site_app.dart_twin import hand_over

    hand_over("smoke")  # before the browser library is loaded: the Dart one needs none

from PIL import Image  # noqa: E402 - see above
from playwright.sync_api import Page, sync_playwright  # noqa: E402 - see above

CHROMIUM = "/usr/local/bin/chromium"
PHONE_UA = (
    "Mozilla/5.0 (Linux; Android 15; Pixel 9) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/155.0.0.0 Mobile Safari/537.36"
)
VIEWS: dict[str, dict[str, Any]] = {
    "desktop": {"viewport": {"width": 1280, "height": 800}},
    "phone": {
        "viewport": {"width": 390, "height": 844},
        "device_scale_factor": 2,
        "is_mobile": True,
        "has_touch": True,
        "user_agent": PHONE_UA,
    },
}
ARGS = ["--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--disable-extensions"]
# With a display named in its environment, headless Chromium leaves a Godot canvas black (1 colour, not 1103).
BROWSER_ENV = {k: v for k, v in os.environ.items() if k not in ("DISPLAY", "WAYLAND_DISPLAY")}
ICONS = ("/favicon.ico", "/logo/favicon.svg")  # the site's own, not on the test server
MIN_COLOURS = 8
PAINT_TRIES = 30
# sandbox.js replaces `window.localStorage`, and the real one cannot be found again
# after that (it is an own property of the window). Keep a handle before any page script.
KEEP_STORAGE = "window.__rawStorage = window.localStorage;"
STORED = """() => {
  const real = window.__rawStorage;
  return Array.from({length: real.length}, (_, i) => real.key(i));
}"""


def colours(png: bytes) -> int:
    """How many distinct colours a shrunk screenshot has; 1 means blank."""
    small = Image.open(io.BytesIO(png)).convert("RGB").resize((160, 160))
    return len(small.getcolors(160 * 160) or [])


def card(png: bytes, path: Path) -> None:
    """The phone screenshot at 1x as WebP, for the app list."""
    image = Image.open(io.BytesIO(png)).convert("RGB")
    image.thumbnail((390, 844))
    image.save(path, "WEBP", quality=78, method=6)


def wait_painted(page: Page) -> tuple[bytes, int]:
    """Screenshot once the page has painted something, or the last blank one."""
    shot, seen = b"", 0
    for _ in range(PAINT_TRIES):
        page.wait_for_timeout(1000)
        shot = page.screenshot()
        seen = colours(shot)
        if seen >= MIN_COLOURS:
            page.wait_for_timeout(2000)
            shot = page.screenshot()
            return shot, colours(shot)
    return shot, seen


def visit(page: Page, url: str, name: str) -> tuple[list[str], bytes, dict[str, Any]]:
    """Load the app in one viewport: (problems, screenshot, facts)."""
    bad: list[str] = []
    size = {"bytes": 0}
    origin = "/".join(url.split("/")[:3])

    def on_request(request: Any) -> None:
        if not request.url.startswith((origin, "data:", "blob:", "about:")):
            bad.append(f"asked another host: {request.url[:160]}")

    def on_response(response: Any) -> None:
        size["bytes"] += int(response.headers.get("content-length", 0))
        if response.status >= 400 and not response.url.endswith(ICONS):
            bad.append(f"HTTP {response.status}: {response.url[:160]}")

    def on_console(message: Any) -> None:
        if message.type == "error" and not any(icon in str(message.location) for icon in ICONS):
            bad.append(f"console error: {message.text[:300]}")

    page.add_init_script(KEEP_STORAGE)
    page.on("request", on_request)
    page.on("response", on_response)
    page.on("console", on_console)
    page.on("pageerror", lambda error: bad.append(f"uncaught: {str(error)[:300]}"))
    page.goto(url, wait_until="load", timeout=90_000)
    shot, seen = wait_painted(page)
    if seen < MIN_COLOURS:
        bad.append(f"blank page: {seen} colour(s)")
    wide = page.evaluate("document.documentElement.scrollWidth - window.innerWidth")
    if wide > 1:
        bad.append(f"page is {wide}px wider than the screen")
    if not page.evaluate("!!document.querySelector('meta[name=viewport]')"):
        bad.append("no viewport meta tag")
    prefix = f"app:{name}:"
    stray = [key for key in page.evaluate(STORED) if not key.startswith(prefix)]
    if stray:
        bad.append(f"storage outside {prefix}: {stray[:5]}")
    return sorted(set(bad)), shot, {"loaded_mb": round(size["bytes"] / 1e6, 1), "colours": seen}


def check_view(view: str, args: argparse.Namespace) -> dict[str, Any]:
    """One viewport in a browser of its own (Playwright's sync API stays in one thread)."""
    with sync_playwright() as p:
        browser = p.chromium.launch(executable_path=CHROMIUM, args=ARGS, env=BROWSER_ENV)
        try:
            bad, shot, facts = visit(browser.new_context(**VIEWS[view]).new_page(), args.url, args.name)
        except Exception as exc:  # noqa: BLE001 - any failure is the verdict
            bad, shot, facts = [f"did not load: {str(exc)[:300]}"], b"", {}
        browser.close()
    if args.shots and shot:
        args.shots.mkdir(parents=True, exist_ok=True)
        (args.shots / f"{args.name}-{view}.png").write_bytes(shot)
        if view == "phone":
            card(shot, args.shots / f"{args.name}-card.webp")
    return {"problems": bad, **facts}


def main(argv: list[str] | None = None) -> int:
    """Check every viewport; print a JSON verdict."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("url")
    parser.add_argument("--name", required=True)
    parser.add_argument("--shots", type=Path)
    args = parser.parse_args(argv)
    with ThreadPoolExecutor() as pool:
        verdict = dict(zip(VIEWS, pool.map(lambda view: check_view(view, args), VIEWS), strict=True))
    print(json.dumps(verdict, indent=1))
    return int(any(v["problems"] for v in verdict.values()))


if __name__ == "__main__":
    sys.exit(main())

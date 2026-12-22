# /// script
# requires-python = ">=3.12"
# dependencies = ["playwright==1.66.1", "pillow==13.0.0"]
# ///
"""Real-browser check of smoke.py's storage rule: `uv run --script site_app/tests/check_smoke.py`."""

import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

from playwright.sync_api import sync_playwright

from site_app import publish, serve, smoke

PAGE = (
    '<!doctype html><html><head><meta name="viewport" content="width=device-width">'
    '</head><body><script src="a.js"></script></body></html>'
)

with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    for name in ("boxed", "loose"):
        (root / name).mkdir()
        (root / name / "index.html").write_text(PAGE)
        (root / name / "a.js").write_text("localStorage.setItem('k', 'v');")
    publish.inject(root / "boxed", "boxed")  # "loose" stays without the sandbox
    server = serve.start(root)
    base = f"http://127.0.0.1:{server.server_address[1]}/apps"
    with sync_playwright() as p:
        browser = p.chromium.launch(executable_path=smoke.CHROMIUM, env=smoke.BROWSER_ENV)
        for name, stray in (("boxed", False), ("loose", True)):
            page = browser.new_context().new_page()
            bad, _, _ = smoke.visit(page, f"{base}/{name}/", name)
            got = any(problem.startswith("storage outside") for problem in bad)
            assert got is stray, (name, bad)
        browser.close()
print("smoke storage rule: pass")

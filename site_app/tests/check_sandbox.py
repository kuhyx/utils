# /// script
# requires-python = ">=3.12"
# dependencies = ["playwright==1.66.1"]
# ///
"""Real-browser check of sandbox.js and the policy: `uv run --script site_app/tests/check_sandbox.py`."""

import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

from playwright.sync_api import sync_playwright

from site_app import publish, serve

PAGE = '<!doctype html><html><head><meta name="viewport" content="width=device-width"></head><body>x</body></html>'
WRITE = """async (v) => {
  localStorage.setItem('k', v); localStorage.direct = v;
  await new Promise((ok, no) => { const r = indexedDB.open('db', 1);
    r.onupgradeneeded = () => r.result.createObjectStore('s');
    r.onsuccess = () => { const t = r.result.transaction('s', 'readwrite');
      t.objectStore('s').put(v, 'k'); t.oncomplete = () => { r.result.close(); ok(); }; };
    r.onerror = no; });
}"""
READ = """async () => {
  const db = await new Promise((ok) => { const r = indexedDB.open('db', 1);
    r.onsuccess = () => { const q = r.result.transaction('s').objectStore('s').get('k');
      q.onsuccess = () => { r.result.close(); ok(q.result); }; }; });
  return [localStorage.getItem('k'), localStorage.direct, localStorage.length,
          Object.keys(localStorage).sort().join(), (await indexedDB.databases()).map(d => d.name).join(), db];
}"""
BLOCKED = "async (u) => { try { await fetch(u, {mode: 'no-cors'}); return false; } catch { return true; } }"

with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    for name in ("one", "two"):
        (root / name).mkdir()
        (root / name / "index.html").write_text(PAGE)
        publish.inject(root / name, name)
    server = serve.start(root)
    base = f"http://127.0.0.1:{server.server_address[1]}/apps"
    with sync_playwright() as p:
        browser = p.chromium.launch(executable_path="/usr/local/bin/chromium")
        page = browser.new_context().new_page()
        for name in ("one", "two"):
            page.goto(f"{base}/{name}/")
            page.evaluate(WRITE, name)
        for name in ("one", "two"):
            page.goto(f"{base}/{name}/")
            page.reload()
            got = page.evaluate(READ)
            assert got == [name, name, 2, "direct,k", "db", name], got
        page.evaluate("localStorage.clear()")
        page.goto(f"{base}/one/")
        assert page.evaluate("localStorage.getItem('k')") == "one", "clear() reached another app"
        (root / "shared/fonts").mkdir(parents=True)
        (root / "shared/fonts/x.woff2").write_text("font")
        font = "async () => (await fetch('https://fonts.gstatic.com/s/x.woff2')).text()"
        assert page.evaluate(font) == "font", "the engine's font request left the site"
        for host in ("https://todo.kuhy.duckdns.org/", "https://example.com/"):
            assert page.evaluate(BLOCKED, host), f"{host} was reachable"
        browser.close()
print("sandbox: pass")

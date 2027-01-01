"""Put Pyodide (Python in the browser) at /apps/shared/pyodide/, once for every app.

    python3 ~/src/utils/site_app/pyodide.py [VERSION]

The full release, so `loadPackage` finds numpy, pillow and the rest on this
site. Does nothing when that version is already there.
"""

from __future__ import annotations

import shutil
import subprocess
import sys
import tempfile
import urllib.request
from pathlib import Path

if __package__ in (None, ""):  # pragma: no cover - plain-script import path
    sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from site_app import publish
from site_app.dart_twin import hand_over

VERSION = "314.0.8"
URL = "https://github.com/pyodide/pyodide/releases/download/{v}/pyodide-{v}.tar.bz2"
STAMP = "VERSION"


def install(version: str = VERSION) -> bool:
    """Download and unpack one release; False when it was there already."""
    target = publish.LIVE / publish.SHARED / "pyodide"
    stamp = target / STAMP
    if stamp.is_file() and stamp.read_text(encoding="utf-8").strip() == version:
        return False
    target.parent.mkdir(parents=True, exist_ok=True)
    with publish.locked("shared"), tempfile.TemporaryDirectory(dir=target.parent, prefix=".pyodide-") as tmp:
        packed = Path(tmp) / "release.tar.bz2"
        with urllib.request.urlopen(URL.format(v=version), timeout=60) as reply, packed.open("wb") as out:
            shutil.copyfileobj(reply, out)
        subprocess.run(["tar", "-xjf", str(packed), "-C", tmp], check=True)
        fresh = Path(tmp) / "pyodide"
        publish.squeeze(fresh)
        (fresh / STAMP).write_text(version + "\n", encoding="utf-8")
        shutil.rmtree(target, ignore_errors=True)
        fresh.rename(target)
    return True


if __name__ == "__main__":  # pragma: no cover - thin CLI
    hand_over("pyodide")
    wanted = sys.argv[1] if len(sys.argv) > 1 else VERSION
    print(f"pyodide {wanted}: {'installed' if install(wanted) else 'already there'}")

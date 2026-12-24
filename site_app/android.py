"""Pack a repo's browser app as an Android app for kuhy's app store.

publish.py calls this for each app with a `[site_app.android]` table: the build
it staged (sandboxed and scanned) goes into an APK with one shared WebView
activity (android/java) around it. It works offline and has no INTERNET
permission. No Gradle: aapt2, javac and d8 take some 5 seconds, and
the activity is compiled once for all apps.
"""

from __future__ import annotations

import hashlib
import json
import os
import re
import shutil
import subprocess
import tempfile
import urllib.request
from pathlib import Path

from repo_contract.site_app import SiteApp
from site_app.headers import CSP

HERE = Path(__file__).resolve().parent
TEMPLATE = HERE / "android"
OUT = Path.home() / ".cache/site-apps/android"
SDK = Path(os.environ.get("ANDROID_HOME", Path.home() / "sdk/foss-android-sdk"))
TOOLS = SDK / "build-tools/36.0.0"
PLATFORM = SDK / "platforms/android-36/android.jar"
# The SDK packages of a free build have no d8, so it comes from Google's Maven, pinned.
D8 = "https://dl.google.com/dl/android/maven2/com/android/tools/r8/8.13.19/r8-8.13.19.jar"
D8_SHA256 = "7712edbae6a71f35937ffc1bd5f4c202919ef2a5e58d3c3544015a868a3cf457"
DEX_FLAGS = ("--release", "--min-api", "30")
KEY = Path.home() / ".android/release/key.properties"
STORE = Path.home() / "src/app-store/scripts/store.sh"
FIRST_SCRIPT = re.compile(r"<script\b.*?</script>", re.DOTALL)
SHIM = "_android.js"
PYODIDE = "/apps/shared/pyodide/"
CORE = ("pyodide.js", "pyodide.mjs", "pyodide.asm.*", "python_stdlib.zip", "pyodide-lock.json")
LOADS = re.compile(r"loadPackage\(([^)]*)\)")
QUOTED = re.compile(r"[\"']([\w.-]+)[\"']")
SCRIPTS = {".html", ".js", ".mjs"}
# (SVG in the icon folder, resource it becomes, pixels)
ICONS = (
    ("icon.svg", "mipmap-xxxhdpi/ic_launcher.png", 192),
    ("icon_foreground.svg", "drawable-xxxhdpi/ic_front_art.png", 432),
    ("icon_monochrome.svg", "drawable-xxxhdpi/ic_mono_art.png", 432),
)


class Failed(RuntimeError):
    """The app could not be packed or shelved; the message says why."""


def package(app: SiteApp) -> str:
    """The application id: fixed for good, since the phone knows the app by it."""
    return f"com.kuhy.{app.name.replace('-', '_')}"


def run(*args: object, cwd: Path | None = None, env: dict[str, str] | None = None) -> str:
    """One tool's output; its errors on failure."""
    given = [str(arg) for arg in args]
    done = subprocess.run(given, cwd=cwd, env=env, capture_output=True, text=True, check=False)
    if done.returncode:
        raise Failed(f"{Path(given[0]).name} failed:\n{(done.stderr or done.stdout)[-2000:]}")
    return done.stdout


def python_files(root: Path, shared: Path) -> list[Path]:
    """The Pyodide files the build under `root` loads: the runtime, and each package it names with what that needs."""
    code = [path.read_text(encoding="utf-8") for path in sorted(root.rglob("*")) if path.suffix in SCRIPTS]
    using = [text for text in code if PYODIDE in text]
    if not using:
        return []
    home = shared / "pyodide"
    files = [path for name in CORE for path in sorted(home.glob(name)) if path.suffix not in (".br", ".gz")]
    known = json.loads((home / "pyodide-lock.json").read_text(encoding="utf-8"))["packages"]
    todo = [name for text in using for call in LOADS.findall(text) for name in QUOTED.findall(call)]
    done: set[str] = set()
    while todo:
        name = todo.pop().lower()
        if name in done:
            continue
        if name not in known:
            raise Failed(f"loadPackage names {name!r}, which Pyodide does not have")
        done.add(name)
        files.append(home / known[name]["file_name"])
        todo += known[name]["depends"]
    return files


def lay_out(root: Path, app: SiteApp, shared: Path, assets: Path) -> None:
    """Fill the APK's assets: the staged build with bridge.js in each page, the shared files it uses, the policy."""
    site = assets / "site" / app.name
    shutil.copytree(root, site)
    shutil.copyfile(TEMPLATE / "bridge.js", site / SHIM)
    for page in site.rglob("*.html"):
        text = page.read_text(encoding="utf-8")
        first = FIRST_SCRIPT.search(text)
        if not first or f"/apps/{app.name}/_sandbox.js" not in first.group():
            raise Failed(f"{page.relative_to(site)} is not a page publish.stage made")
        tag = f'<script src="/apps/{app.name}/{SHIM}"></script>'
        page.write_text(text[: first.end()] + tag + text[first.end() :], encoding="utf-8")
    for path in python_files(root, shared):
        target = assets / "site/shared/pyodide" / path.name
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(path, target)
    (assets / "policy.txt").write_text(CSP, encoding="utf-8")


def dexer() -> Path:
    """The d8 jar, downloaded once."""
    jar = OUT / D8.rsplit("/", 1)[1]
    if not jar.is_file():
        with urllib.request.urlopen(D8, timeout=60) as reply:  # noqa: S310 - fixed https URL
            raw = reply.read()
        if hashlib.sha256(raw).hexdigest() != D8_SHA256:
            raise Failed(f"{D8} is not the pinned file")
        part = jar.with_suffix(f".{os.getpid()}")
        part.write_bytes(raw)
        part.replace(jar)
    return jar


def code_key(sources: list[Path], flags: list[str]) -> str:
    """What the compiled activity is made of: its sources, the pinned d8, the flags and the SDK it is built against."""
    seen = hashlib.sha256("\0".join([D8_SHA256, *flags, *DEX_FLAGS]).encode())
    for path in [PLATFORM, *sources]:
        seen.update(f"\0{path.name}\0{hashlib.sha256(path.read_bytes()).hexdigest()}".encode())
    return seen.hexdigest()[:16]


def compile_code(work: Path) -> Path:
    """The activity as classes.dex, compiled once: no app changes it, and each compile waits for a build slot."""
    sources = sorted((TEMPLATE / "java").rglob("*.java"))
    flags = ["-nowarn", "-encoding", "UTF-8", "--release", "17", "-Xlint:-options", "-XDstringConcat=inline"]
    kept = OUT / f"classes-{code_key(sources, flags)}.dex"
    if kept.is_file():
        return kept
    classes, dex = work / "classes", work / "dex"
    dex.mkdir()
    run("javac", *flags, "-cp", PLATFORM, "-d", classes, *sources)
    found = sorted(classes.rglob("*.class"))
    run("java", "-cp", dexer(), "com.android.tools.r8.D8", *DEX_FLAGS, "--lib", PLATFORM, "--output", dex, *found)
    part = kept.with_suffix(f".{os.getpid()}")
    shutil.copyfile(dex / "classes.dex", part)
    part.replace(kept)
    return kept


def resources(repo: Path, app: SiteApp, work: Path) -> Path:
    """The template's resources plus the app's icons, compiled."""
    res = work / "res"
    shutil.copytree(TEMPLATE / "res", res)
    for source, target, size in ICONS:
        art = repo / app.android.icon / source
        if not art.is_file():
            raise Failed(f"{art.relative_to(repo)} is missing: testsAndMisc python_pkg/app_icons draws it")
        (res / target).parent.mkdir(exist_ok=True)
        run("rsvg-convert", "-w", size, "-h", size, art, "-o", res / target)
    run(TOOLS / "aapt2", "compile", "--dir", res, "-o", work / "res.zip")
    return work / "res.zip"


def sign(apk: Path, out: Path) -> None:
    """Align the APK and sign it with kuhy's release key; the passwords go by environment, not by command line."""
    lines = KEY.read_text(encoding="utf-8").splitlines()
    key = dict(line.split("=", 1) for line in lines if "=" in line and not line.startswith("#"))
    run(TOOLS / "zipalign", "-f", "4", apk, out)
    env = {**os.environ, "SITE_KS": key["storePassword"], "SITE_KEY": key["keyPassword"]}
    where = ["--ks", key["storeFile"], "--ks-key-alias", key["keyAlias"], "--ks-pass", "env:SITE_KS", "--key-pass", "env:SITE_KEY"]
    run(TOOLS / "apksigner", "sign", *where, out, env=env)
    out.with_name(out.name + ".idsig").unlink(missing_ok=True)


def pack(repo: Path, app: SiteApp, root: Path, *, code: int, version: str, debug: bool = False) -> Path:
    """Build the signed APK of the staged build `root`; `root`'s sibling `shared` holds Pyodide."""
    OUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="site-android-") as tmp:
        work = Path(tmp)
        lay_out(root, app, root.parent / "shared", work / "assets")
        manifest = (TEMPLATE / "AndroidManifest.xml").read_text(encoding="utf-8")
        for mark, value in (("PACKAGE", package(app)), ("LABEL", app.android.label), ("NAME", app.name)):
            manifest = manifest.replace(f"@{mark}@", value)
        (work / "AndroidManifest.xml").write_text(manifest, encoding="utf-8")
        made = resources(repo, app, work)
        flags = ["--version-code", code, "--version-name", version, *(["--debug-mode"] if debug else [])]
        base = ["-o", work / "app.apk", "-I", PLATFORM, "--manifest", work / "AndroidManifest.xml"]
        run(TOOLS / "aapt2", "link", *base, *flags, made)
        shutil.copyfile(compile_code(work), work / "classes.dex")
        # Zipped by hand: aapt2 leaves out folders that start with "_", as Astro's do.
        run("zip", "-qr", "-X", "app.apk", "classes.dex", "assets", cwd=work)
        sign(work / "app.apk", OUT / f"{app.name}.apk")
    return OUT / f"{app.name}.apk"


def digest(repo: Path, app: SiteApp, root: Path) -> str:
    """What the APK is made of, so an unchanged app does not become a new release."""
    total = hashlib.sha256(repr((app.name, app.android, CSP)).encode())
    icons = [repo / app.android.icon / name for name, _, _ in ICONS]
    for path in [*sorted(root.rglob("*")), *sorted(TEMPLATE.rglob("*")), *icons]:
        if path.is_file():
            total.update(path.name.encode() + b"\0" + path.read_bytes())
    return total.hexdigest()


def shelve(repo: Path, app: SiteApp, root: Path) -> str:
    """Pack the next release and add it to the store; say what happened."""
    stamp, now = OUT / f"{app.name}.shelved", digest(repo, app, root)
    if stamp.is_file() and stamp.read_text(encoding="utf-8") == now:
        return "the phone app is on the shelf already, nothing changed"
    plan = json.loads(run(STORE, "next", package(app), "--repo", repo))
    apk = pack(repo, app, root, code=plan["version_code"], version=plan["version_name"])
    # The scan passed and the build has no private input, so a public repo's app may be public too.
    run(STORE, "add", apk, "--repo", plan["repo"], "--commit", plan["commit"], "--notes", plan["notes"], "--nothing-private")
    stamp.write_text(now, encoding="utf-8")
    return f"the phone app {app.android.label} {plan['version_name']} ({plan['release_name']}) is on the shelf"

"""Launcher rules for every Flutter app in a repo (kuhy, 2026-10-23).

Applies to each tracked `pubspec.yaml` whose `dependencies:` include the
Flutter SDK (and that is not a `flutter: plugin:`) and that has a platform
directory beside it (`android/`, `ios/`, `web/`, `linux/`, `windows/` or
`macos/`), at the repo root or nested (screen-locker's workout_app):

1. the launcher name (`launcher_label.py`), Android apps only;
2. every tracked `*.desktop` file's `[Desktop Entry] Name=` meets the same rule;
3. a suffixed variant stays off the launcher (`android_manifest.py`), Android
   apps only;
4. every app, web- or desktop-only too (kuhy, 2026-12-18: "ALL apps have
   icons"): `assets/icon/icon_foreground.png` exists and fills the family ink
   circle (`png_ink.py`), unless the app's `repo-contract.toml` declares

       [launcher_icon]
       skip = "<why this app cannot ship the PNG foreground>"

A repo whose apps nobody works on any more opts out of all four with a
`[launcher] skip = "<why>"` in the `repo-contract.toml` at its root (kuhy,
2026-12-24, for the archive).
"""

from __future__ import annotations

import re
import subprocess
import tomllib
from pathlib import Path, PurePosixPath

from repo_contract import android_manifest, launcher_label, png_ink
from repo_contract.stacks import PRUNE

CONFIG = Path("repo-contract.toml")
TABLE = "launcher_icon"
REPO_TABLE = "launcher"
ICON = Path("assets/icon/icon_foreground.png")
# Every app ships a family icon (kuhy, 2026-12-18): a missing one fails too.
# The message is the whole rulebook pointer, so no prompt has to carry it.
MISSING = (
    f"{ICON} missing: every app needs a family icon, see"
    " ~/src/testsAndMisc/python_pkg/app_icons/README.md"
    f' (or [{TABLE}] skip = "<why>" in {CONFIG})'
)
# Platform dirs that make a Flutter package an app that ships an icon.
PLATFORMS = ("android", "ios", "web", "linux", "windows", "macos")
_SDK = re.compile(r"^\s+sdk:\s*flutter\s*$")


class ConfigError(ValueError):
    """`[launcher]` or `[launcher_icon]` exists but is malformed."""


def _tracked(repo: Path, *patterns: str) -> list[PurePosixPath] | None:
    """Tracked paths matching `patterns`; None when git cannot list them."""
    done = subprocess.run(
        ["git", "-C", str(repo), "ls-files", "-z", "--", *patterns],
        capture_output=True,
        text=True,
        check=False,
    )
    if done.returncode != 0:
        return None
    return [PurePosixPath(p) for p in done.stdout.split("\0") if p]


def _block(pubspec: Path, key: str) -> list[str]:
    """Code lines (comments stripped) indented under top-level `key:`."""
    try:
        lines = pubspec.read_text(encoding="utf-8").splitlines()
    except (OSError, UnicodeDecodeError):
        return []
    inside, found = False, []
    for line in lines:
        code = line.split("#", 1)[0].rstrip()  # comments never end a block
        if not code.strip():
            continue
        if not code[0].isspace():
            inside = code == f"{key}:"
        elif inside:
            found.append(code)
    return found


def _is_plugin(pubspec: Path) -> bool:
    """Whether the top-level `flutter:` block declares a `plugin:`.

    A plugin keeps an `android/` directory but ships no launcher activity, so
    the app rules (label, variants, icon) have nothing to check in it.
    """
    return any(code.strip() == "plugin:" for code in _block(pubspec, "flutter"))


def _needs_flutter(pubspec: Path) -> bool:
    """Whether the top-level `dependencies:` block pulls in the Flutter SDK."""
    return any(_SDK.match(code) for code in _block(pubspec, "dependencies"))


def flutter_apps(repo: Path, platforms: tuple[str, ...] = ("android",)) -> list[Path]:
    """Flutter app dirs in `repo` with any of `platforms` (root-only outside git)."""
    found = _tracked(repo, "pubspec.yaml", "*/pubspec.yaml")
    rels = [PurePosixPath("pubspec.yaml")] if found is None else found
    apps = []
    for rel in sorted(rels):
        if PRUNE.intersection(rel.parts):
            continue
        app = repo / rel.parent
        pubspec = app / "pubspec.yaml"
        if (
            any((app / p).is_dir() for p in platforms)
            and _needs_flutter(pubspec)
            and not _is_plugin(pubspec)
        ):
            apps.append(app)
    return apps


def _desktop_name(text: str) -> list[str]:
    """`Name=` values of the `[Desktop Entry]` group (not actions/locales)."""
    names, inside = [], False
    for line in text.splitlines():
        if line.startswith("["):
            inside = line.strip() == "[Desktop Entry]"
        elif inside and line.startswith("Name="):
            names.append(line[len("Name=") :].strip())
    return names


def desktop_problems(repo: Path) -> list[str]:
    """Rule 2 over every tracked .desktop file in the repo."""
    out = []
    for rel in _tracked(repo, "*.desktop") or []:
        try:
            text = (repo / rel).read_text(encoding="utf-8")
        except (OSError, UnicodeDecodeError):
            out.append(f"{rel}: unreadable")
            continue
        names = _desktop_name(text)
        if not names:
            out.append(f"{rel}: no Name= in [Desktop Entry]")
        for name in names:
            out += [
                f"{rel}: Name={p}"
                for p in launcher_label.label_problems(name, words=True)
            ]
    return out


def table_skip(folder: Path, name: str) -> str | None:
    """The `[<name>] skip` reason in `folder`'s config; None without the table."""
    path = folder / CONFIG
    if not path.is_file():
        return None
    try:
        data = tomllib.loads(path.read_text(encoding="utf-8"))
    except tomllib.TOMLDecodeError as exc:
        raise ConfigError(f"not valid TOML: {exc}") from exc
    if name not in data:
        return None
    table = data[name]
    if not isinstance(table, dict):
        raise ConfigError(f"'{name}' must be a table: [{name}]")
    unknown = sorted(set(table) - {"skip"})
    if unknown:
        raise ConfigError(f"unknown key(s) in [{name}]: {', '.join(unknown)}")
    reason = table.get("skip")
    if not isinstance(reason, str) or not reason.strip():
        raise ConfigError(f'[{name}] skip = "<reason>" needs a non-empty reason')
    return reason


def icon_skip(app: Path) -> str | None:
    """The `[launcher_icon] skip` reason; None when the icon rule applies."""
    return table_skip(app, TABLE)


def repo_skip(repo: Path) -> str | None:
    """The root `[launcher] skip` reason; None when the launcher rules apply."""
    return table_skip(repo, REPO_TABLE)


def _icon(app: Path) -> list[str]:
    try:
        if icon_skip(app) is not None:
            return []
    except ConfigError as exc:
        return [f"{CONFIG}: {exc}"]
    if not (app / ICON).is_file():
        return [MISSING]
    return png_ink.icon_problems(app / ICON, str(ICON))


def problems(repo: Path) -> list[str]:
    """Every launcher-rule violation in `repo`, prefixed `launcher[ [app]]: `."""
    apps = flutter_apps(repo, PLATFORMS)
    if not apps:
        return []
    try:
        if repo_skip(repo) is not None:
            return []
    except ConfigError as exc:
        return [f"launcher: {CONFIG}: {exc}"]
    out = []
    for app in apps:
        rel = app.relative_to(repo).as_posix()
        prefix = "launcher: " if rel == "." else f"launcher [{rel}]: "
        found: list[str] = []
        if (app / "android").is_dir():
            found += launcher_label.problems(app)
            found += android_manifest.variant_problems(app)
        found += _icon(app)
        out += [prefix + p for p in found]
    return out + [f"launcher: {p}" for p in desktop_problems(repo)]

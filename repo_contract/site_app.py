"""Every public repo owes a browser version for the site, or a reason for none.

kuhy, 2026-12-22: "make it a new requirement for all repos that they need to
work and be as functional as possible if deployed on my site", and the same day:
"i only meant public repos no private repos please". The version
runs at https://kuhy.duckdns.org/apps/<name>/ with no backend at all: whatever
a visitor types stays in that visitor's browser. repo-contract.toml says how:

    [site_app]                      # or several [[site_app]] tables
    name = "todo"                   # URL slug
    title = "Todo"
    summary = "Notes and tasks, kept in your browser."
    kind = "tool"                   # tool | game
    build = "scripts/build_site_app.sh"
    dist = "build/site"
    limits = "No sync."             # optional: what the browser cannot do
    allow = ["text"]                # optional: strings the leak scan may meet

    [site_app]
    skip = "a library, nothing to open"

The gate here is static, so the CI runner needs no install; `visibility.py`
tells it which repos are public. `site_app/publish.py`
builds, scans, loads the page on a desktop and a phone viewport, and deploys.
"""

from __future__ import annotations

import re
import shlex
import tomllib
from dataclasses import dataclass
from pathlib import Path
from typing import Any

CONFIG = Path("repo-contract.toml")
TABLE = "site_app"
KINDS = ("tool", "game")
REQUIRED = ("name", "title", "summary", "kind", "build", "dist")
OPTIONAL = ("limits", "allow")
SLUG = re.compile(r"^[a-z0-9]+(-[a-z0-9]+)*$")
RESERVED = ("catalog", "shared")
MIN_REASON = 10


class ConfigError(ValueError):
    """The `[site_app]` table exists but is malformed."""


@dataclass(frozen=True)
class SiteApp:
    """One browser app a repo ships."""

    name: str
    title: str
    summary: str
    kind: str
    build: str
    dist: str
    limits: str = ""
    allow: tuple[str, ...] = ()


@dataclass(frozen=True)
class Config:
    """What a repo offers: apps, or the reason it offers none."""

    apps: tuple[SiteApp, ...] = ()
    skip: str | None = None


def _text(table: dict[str, Any], key: str) -> str:
    """A required, non-empty, filled-in string value."""
    value = table.get(key)
    if not isinstance(value, str) or not value.strip():
        raise ConfigError(f"{key} must be a non-empty string")
    if "<FILL IN>" in value:
        raise ConfigError(f"{key} is still <FILL IN>")
    return value.strip()


def _app(table: dict[str, Any]) -> SiteApp:
    """One table as a SiteApp."""
    unknown = sorted(set(table) - set(REQUIRED) - set(OPTIONAL))
    if unknown:
        raise ConfigError(f"unknown key(s): {', '.join(unknown)}")
    values = {key: _text(table, key) for key in REQUIRED}
    if not SLUG.match(values["name"]) or values["name"] in RESERVED:
        raise ConfigError(f"name {values['name']!r} is not a usable URL slug")
    if values["kind"] not in KINDS:
        raise ConfigError(f"kind must be one of {', '.join(KINDS)}")
    dist = Path(values["dist"])
    if dist.is_absolute() or ".." in dist.parts:
        raise ConfigError("dist must be a path inside the repo")
    allow = table.get("allow", [])
    if not isinstance(allow, list) or not all(isinstance(a, str) and a for a in allow):
        raise ConfigError("allow must be a list of non-empty strings")
    limits = _text(table, "limits") if "limits" in table else ""
    return SiteApp(**values, limits=limits, allow=tuple(allow))


def load(repo: Path) -> Config | None:
    """The repo's config; None without a table; ConfigError when malformed."""
    path = repo / CONFIG
    if not path.is_file():
        return None
    try:
        raw = tomllib.loads(path.read_text(encoding="utf-8")).get(TABLE)
    except (OSError, UnicodeDecodeError, tomllib.TOMLDecodeError) as exc:
        raise ConfigError(f"unreadable {CONFIG}: {exc}") from exc
    if raw is None:
        return None
    if isinstance(raw, dict) and "skip" in raw:
        reason = _text(raw, "skip")
        if len(raw) > 1:
            raise ConfigError("skip stands alone: drop it or the other keys")
        if len(reason) < MIN_REASON:
            raise ConfigError("skip needs a real reason")
        return Config(skip=reason)
    tables = [raw] if isinstance(raw, dict) else raw
    if not isinstance(tables, list) or not all(isinstance(t, dict) for t in tables):
        raise ConfigError("must be a table or an array of tables")
    apps = tuple(_app(table) for table in tables)
    names = [app.name for app in apps]
    if len(set(names)) != len(names):
        raise ConfigError("two apps share one name")
    return Config(apps=apps)


def _missing_script(repo: Path, build: str) -> str | None:
    """The repo-relative script a build command starts with, if it is absent."""
    try:
        words = shlex.split(build)
    except ValueError:
        return build
    for word in words[:2]:
        if "/" in word and word.endswith((".sh", ".py", ".mjs", ".js", ".ts")):
            return None if (repo / word).is_file() else word
    return None


def problems(repo: Path, *, public: bool) -> list[str]:
    """Violations of the browser-version rule, each prefixed `site-app:`.

    Only a public repo owes a table; one that is there must be right anywhere.
    """
    try:
        config = load(repo)
    except ConfigError as exc:
        return [f"site-app: [{TABLE}] in {CONFIG}: {exc}"]
    if config is None:
        if not public:
            return []
        return [
            (
                f"site-app: no [{TABLE}] table in {CONFIG}: every public repo ships a browser"
                " version for kuhy.duckdns.org/apps, or a skip reason"
                " (~/src/utils/site_app/CLAUDE.md)"
            )
        ]
    found = []
    for app in config.apps:
        missing = _missing_script(repo, app.build)
        if missing:
            found.append(f"site-app: {app.name}: build script {missing} does not exist")
    return found

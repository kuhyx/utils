"""Each thing an app shows explains itself in at most one word (kuhy, 2026-12-30).

"each 'thing' on each and every app/repo should get AT MOST ONE explanatory word, like icon - word". A thing is one
label, button, tooltip, title, hint, or part of a notification. Numbers, units, live data and the app's own name are
no words. Where an icon and a word are not enough, show what a click does: a tooltip with a short looping drawing
(`AppTip` in design_system, `data-demo` in web_ui).

Not counted: what a screen reader says, page metadata, logs, and what a terminal prints. Content that kuhy comes to
read (an article, a lesson, a legal text) is named in repo-contract.toml, with the reason:

    [one_word]
    names = ["Cs Coach"]                      # the app's own names
    content = ["src/lessons/**"]              # texts to read
    reason = "the lessons are what the app is for"

Usage: one_word.py [--repo PATH] [FILE...]. Exit 0 clean, 1 texts found (printed), 2 not a repo.
"""

from __future__ import annotations

import argparse
import re
import subprocess
import sys
import tomllib
from collections.abc import Iterator
from fnmatch import fnmatch
from pathlib import Path

if __package__ in (None, ""):  # pragma: no cover - plain-script import path
    sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from repo_contract.one_word_code import Shown, shown
from repo_contract.one_word_count import too_long
from repo_contract.one_word_hook import SUFFIXES
from repo_contract.one_word_markup import android, markup, scene, shell, word_list
from repo_contract.one_word_python import python
from repo_contract.sources import read_text

SHOWN = 12
RULE = "at most one word per thing (utils/repo_contract/README.md, \"Apps use one word\")"
# Nobody opens these: put away, saved pages, or another program's own.
_NOT_APPS = {"archive", "mkidn-granty", "omniroute-tetris-test"}
# Apps whose old texts wait for their cut (card 77522466). A clean app leaves this list; no app joins it. The edit hook
# (one_word_hook.py) reads new texts in these too.
_WAITING = frozenset(
    """
    app-store artgate-gen awesome-mcp-explorer bolero-flavor-keeper book-guard cc-token-lens claude-config
    claude-phone cs2-coach cs2-guard design-gallery diet-guard digital-wellbeing diskmap draft-studio dufs-cloud
    epopeja_karta foss-audit foss-phone-suite google-calendar-client gpu-mvs herosi issue-dashboard kartka
    ksiegowosc leetcode-guard live-subtitle-gen macro-cam mail-client margin-call mpv-watch-tracker octoforge
    osm-transit-planner pacman-yay-gui parody-factory-builder pc-status personal-activity-tracker personal-finance
    personal-website phd-roadmap-app phone-focus-mode pielgrzymka plainfix remont remont-guard screen-locker
    signal-bot sufler system-maintenance teatr-pw testsAndMisc todo-app todoImplementer tunedeck tutor
    unified-messenger universal-todo-lock wake-alarm wiki-kb wsg-grabber
    """.split()
)
_SKIP = re.compile(
    r"(?:^|/)(?:\.[^/]*|node_modules|site-packages|vendor|third_party|venv|build|dist|release|releases|coverage|audit"
    r"|tests?|integration_test|test_driver|testing|e2e|fixtures|__tests__|__mocks__|addons|pdfjs|docs?|scripts|tool|tools"
    r"|migrations|generated|gen|\w+-explanations?|explanations?)/"
    r"|(?:^|/)(?:test_[^/]*|conftest|[^/]*[._](?:test|spec|config|d|min|g|freezed|mocks|gr))\.\w+$"
    r"|(?:^|/)(?:app_localizations\w*|firebase_options|generated_\w+)\.dart$|(?:^|/)(?:debug|profile)/"
)
_FLUTTER = re.compile(r"package:(?:flutter/(?:material|widgets|cupertino)|(?:material|cupertino)_ui/|design_system/)|^part of ", re.MULTILINE)
# `spoken` is the text of a screen reader and may be long; painted, it is a text like any other.
_SPOKEN_SHOWN = re.compile(r"\b(?:(?:word|tooltip|message|title|text)\s*:|Text\()\s*(?:\w+\.)*spoken\b")
_COMPOSE = "androidx.compose"
_LOCALE = re.compile(r"(?:^|/)(?:i18n|locales?|l10n|lang|translations?|messages)(?:/|\.)|\.arb$")
_FRONT = re.compile(r"---\n.*?\n---", re.DOTALL)
_SCRIPT = re.compile(r"<script\b(?![^>]*\b(?:ld\+json|src=))[^>]*>(.*?)</script>", re.DOTALL | re.IGNORECASE)
_LABEL = re.compile(r'(?:<string name="app_name">|android:label="(?!@))([^<"]+)')


def _within(src: str, pattern: re.Pattern[str]) -> Iterator[Shown]:
    """The painted literals of each script in a page."""
    for hit in pattern.finditer(src):
        up = src.count("\n", 0, hit.start(hit.lastindex or 0))
        yield from (Shown(up + n, text) for n, text in shown(hit[hit.lastindex or 0], ui=False, page=markup))


def texts(name: str, src: str) -> Iterator[Shown]:
    """Every text the file `name` puts on a screen."""
    suffix = Path(name).suffix
    if suffix == ".dart":
        yield from shown(src, ui=bool(_FLUTTER.search(src)))
        for hit in _SPOKEN_SHOWN.finditer(src):
            yield Shown(src.count("\n", 0, hit.start()) + 1, f"`{hit[0]}` paints a text for a screen reader")
    elif suffix in (".kt", ".java"):
        yield from shown(src, ui=_COMPOSE in src)
    elif suffix == ".py":
        yield from python(src, markup)
    elif suffix in (".gd", ".lua", ".luau"):
        yield from shown(src, ui=False, hashes=suffix == ".gd")
    elif suffix in (".ts", ".js", ".mjs"):
        yield from shown(src, ui=False, page=markup)
    elif suffix in (".tsx", ".jsx"):
        yield from markup(src)
        yield from shown(src, ui=False)
    elif suffix in (".astro", ".html", ".vue", ".svelte"):
        yield from markup(src)
        yield from _within(src, _SCRIPT)
        yield from _within(src, _FRONT) if suffix == ".astro" else ()
    elif suffix == ".xml" and "/res/" in f"/{name}":
        yield from android(src)
    elif suffix in (".arb", ".json") and _LOCALE.search(name):
        yield from word_list(src)
    elif suffix == ".tscn":
        yield from scene(src)
    elif suffix == ".sh":
        yield from shell(src)


def settings(repo: Path) -> dict:
    """The `[one_word]` table of repo-contract.toml."""
    try:
        table = tomllib.loads(read_text(repo / "repo-contract.toml")).get("one_word", {})
    except tomllib.TOMLDecodeError:
        return {}
    return table if isinstance(table, dict) else {}


def names(repo: Path, table: dict, tracked: list[str]) -> frozenset[str]:
    """The apps' own names: from the settings and the Android label."""
    found = {str(n) for n in table.get("names", [])}
    for name in tracked:
        if name.endswith(("res/values/strings.xml", "main/AndroidManifest.xml")):
            found |= {hit.strip() for hit in _LABEL.findall(read_text(repo / name))}
    return frozenset(found - {""})


def files(repo: Path) -> list[str]:
    """Tracked and new files, as git names them."""
    done = subprocess.run(["git", "-C", str(repo), "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
                          capture_output=True, text=True, check=True)
    return sorted({n for n in done.stdout.split("\0") if n})


def judged(name: str, table: dict) -> bool:
    """Does the rule read this file?"""
    if not name.endswith(SUFFIXES) or _SKIP.search(name):
        return False
    return not (table.get("reason") and any(fnmatch(name, glob) for glob in table.get("content", [])))


def judge(name: str, src: str, own: frozenset[str]) -> list[Shown]:
    """The texts of one file that say more than one word."""
    found = {hit for hit in texts(name, src) if too_long(hit.text, own)}
    return sorted(found)


def _called(repo: Path) -> str:
    """The name of the repo on GitHub; "" before it has one."""
    done = subprocess.run(["git", "-C", str(repo), "remote", "get-url", "origin"], capture_output=True, text=True, check=False)
    return done.stdout.strip().removesuffix(".git").rpartition("/")[2]


def is_app(repo: Path) -> bool:
    """False for the few repos with nothing of kuhy's own to look at."""
    return _called(repo) not in _NOT_APPS


def found_in(repo: Path, only: list[str] | None = None) -> list[tuple[str, Shown]]:
    """(file, text) for each text over one word."""
    if not is_app(repo):
        return []
    table, tracked = settings(repo), files(repo)
    own = names(repo, table, tracked)
    out = []
    for name in only or tracked:
        if judged(name, table):
            src = read_text(repo / name)
            out += [(name, hit) for hit in judge(name, src, own)]
    return out


def say(name: str, hit: Shown) -> str:
    """One finding on one line."""
    text = " ".join(hit.text.replace("\x00", "…").split())
    return f"{name}:{hit.line}: {text[:77] + '...' if len(text) > 80 else text}"


def problems(repo: Path) -> list[str]:
    """What the repo contract reports; [] when each thing has at most one word."""
    table = settings(repo)
    if table.get("content") and not table.get("reason"):
        return ["repo-contract.toml [one_word]: `content` needs a `reason`"]
    if _called(repo) in _WAITING:
        return []
    found = found_in(repo)
    more = [f"one word: {len(found) - SHOWN} more"] if len(found) > SHOWN else []
    return [f"one word: {say(*hit)} ({RULE})" for hit in found[:SHOWN]] + more


def main(argv: list[str] | None = None) -> int:
    """Print each text over one word."""
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--repo", type=Path, default=Path.cwd())
    parser.add_argument("files", nargs="*")
    args = parser.parse_args(argv)
    repo = args.repo.expanduser().resolve()
    if not (repo / ".git").exists():
        print(f"one-word: {repo} is not a git repo", file=sys.stderr)
        return 2
    found = found_in(repo, args.files or None)
    for hit in found:
        print(say(*hit))
    return 1 if found else 0


if __name__ == "__main__":  # pragma: no cover
    sys.exit(main())

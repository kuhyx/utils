"""Each screen holds WCAG 2.2 level AAA (kuhy, 2027-01-01).

"ALL future and continuing websites MUST follow those standards": each commit
meets the faults a text shows here, and the measured ones in scripts/check_wcag.sh
(pages) and `expectWcagAaa` of design_system (Flutter). A line that is right as
it is says so, on it or above it: `wcag-ok: the reason`.
"""

from __future__ import annotations

import re
import tomllib
from pathlib import Path

from repo_contract.component_styles import _FRAME as FRAME
from repo_contract.component_styles import _NOT_APPS as NOT_APPS
from repo_contract.component_styles import _PAGES as PAGES
from repo_contract.component_styles import _SHEETS as SHEETS
from repo_contract.component_styles import _STARTS as STARTS
from repo_contract.component_styles import _git as git
from repo_contract.component_styles import _is_own as is_own
from repo_contract.component_styles import _tracked as tracked_files
from repo_contract.component_styles import _within as within
from repo_contract.site_app import load as load_site
from repo_contract.sources import read_text
from repo_contract.web import CONFIG, SHIM, has_hook
from repo_contract.web import load as load_web

TABLE = "wcag"
DOC = "utils/wcag_dart/CLAUDE.md"
SHOWN = 12
# "Except for not mine repos like cleanup plate and kaliszpsycholog.pl" (kuhy, 2027-01-01).
NOT_HIS = {"cleanup-plate", "kaliszpsycholog-site"}
_IN = r"(?:[^>]|(?<==)>)*"  # the inside of a tag; the > of an arrow function does not end it
_SPREAD = r"\{\.\.\."
_PAGE = [
    (rf"<html\b(?!{_IN}(?:\blang\b|{_SPREAD})){_IN}>", "<html> has no lang"),
    (rf"<img\b(?!{_IN}(?:\balt\b|{_SPREAD})){_IN}>", "an <img> has no alt (alt=\"\" when it only decorates)"),
    (rf"<iframe\b(?!{_IN}(?:\btitle\b|{_SPREAD})){_IN}>", "an <iframe> has no title"),
    (r"user-scalable\s*=\s*(?:no|0)|maximum-scale\s*=", "the viewport stops zoom"),
    (
        r"<meta\b(?=[^>]*http-equiv=[\"']?refresh)(?![^>]*content=[\"']?0\s*[;\"'])[^>]*>",
        "a page that reloads or moves on by itself",
    ),
    (r"\btab[iI]ndex=[\"'{]*[1-9]", "a tabindex above 0 breaks the order of the keys"),
    (r"<(?:marquee|blink)\b", "text that moves by itself"),
    (r"(?<![\w-])outline-none\b", "the focus ring is switched off"),
]
_STYLE = [(r"text-align\s*:\s*justify", "justified text")]
_RING = re.compile(r"(?<![\w-])outline(?:-style|-width)?\s*:\s*(?:none|0)(?![\w.])")
_CODE = [
    (r"TextScaler\.noScaling", "text that does not grow with the phone's text size"),
    (r"TextAlign\.justify", "justified text"),
    (r"MaterialTapTargetSize\.shrinkWrap", "a target under 44 px"),
    (
        r"AppPalette\.(?:accent|info|success|warning|danger)\b|AppPillTone\.\w+\.color\b",
        "a colour of the dark theme; take Theme.of(context).colorScheme or context.statusColors",
    ),
]
_OK = re.compile(r"wcag-ok:\s*\w")
_COMMENT = re.compile(r"\s*//")
_MEASURED = re.compile(r"\bexpectWcagAaa\(")


def faults(suffix: str, text: str) -> list[tuple[int, str]]:
    """Each line of a page, a sheet or Dart code that breaks a rule, and which."""
    if suffix == ".dart":
        rules = _CODE
    else:
        rules = [*(_PAGE if suffix in PAGES else []), *_STYLE]
    found = [(match.start(), kind) for rule, kind in rules for match in re.finditer(rule, text)]
    if suffix != ".dart":
        found += [(match.start(), "the focus ring is switched off") for match in _RING.finditer(text) if _bare(text, match.start())]
    lines = text.split("\n")
    out = set()
    for at, kind in found:
        line = text.count("\n", 0, at)
        if suffix == ".dart" and _COMMENT.match(lines[line]):
            continue
        if not any(map(_OK.search, lines[max(line - 1, 0) : line + 1])):
            out.add((line + 1, kind))
    return sorted(out)


def _bare(text: str, at: int) -> bool:
    """Whether the style rule around `at` also holds for a part the keyboard is on."""
    head = text[: max(text.rfind("{", 0, at), 0)]
    return ":not(:focus-visible)" not in head[max(head.rfind("}"), head.rfind(";"), head.rfind("{")) + 1 :]


def _unmeasured_apps(files: list[Path], tracked: list[Path], repo: Path) -> list[str]:
    """Each Flutter app with no test that measures a screen."""
    out = []
    for app in (path.parent for path in files if path.name == "pubspec.yaml"):
        if not any(STARTS.search(read_text(path)) for path in within(files, app / "lib", ".dart")):
            continue
        # Not `git ls-files` in the folder of the app: a commit sets GIT_DIR, and then that folder is the root.
        if not any(_MEASURED.search(read_text(path)) for path in within(tracked, app / "test", ".dart")):
            pubspec = (app / "pubspec.yaml").relative_to(repo)
            out.append(f"{pubspec}: no test calls expectWcagAaa (package:design_system/testing.dart; {DOC})")
    return out


def _unmeasured_pages(files: list[Path], repo: Path) -> list[str]:
    """One problem when the repo has pages and no browser looks at them."""
    pages = [path for path in files if path.suffix in PAGES and not FRAME.search(read_text(path))]
    try:
        table = tomllib.loads(read_text(repo / CONFIG)).get(TABLE)
        own = table if isinstance(table, dict) else {}
        if "skip" in own:
            reason = own["skip"]
            named = isinstance(reason, str) and reason.strip()
            return [] if named else [f"{CONFIG}: [{TABLE}] skip must say why"]
        web, site = load_web(repo), load_site(repo)
    except ValueError:
        return []  # the rule that owns the table says what is wrong in it
    told = bool({"dist", "url"} & set(own)) or (web is not None and web.mode != "skip") or bool(site and site.apps)
    if not pages:
        return []
    if not told:
        first = min(pages).relative_to(repo)
        return [f"{first}: pages that no browser checks; say in {CONFIG} [{TABLE}] where they are ({DOC})"]
    if (repo / SHIM).is_file() and has_hook(repo):
        return []
    return [f"its pages are not checked at a commit: {SHIM} or its hook is missing ({DOC})"]


def problems(repo: Path) -> list[str]:
    """What breaks WCAG 2.2 level AAA in the files of the repo, and what nobody measures."""
    if Path(git(repo, "rev-parse", "--path-format=absolute", "--git-common-dir").strip()).parent.name in NOT_APPS | NOT_HIS:
        return []
    tracked = tracked_files(repo)
    files = [path for path in tracked if is_own(path.relative_to(repo))]
    code = {path for app in files if app.name == "pubspec.yaml" for path in within(files, app.parent / "lib", ".dart")}
    looked = sorted(code | set(within(files, repo, (*PAGES, *SHEETS))))
    lines = [f"{path.relative_to(repo)}:{line}: {kind}" for path in looked for line, kind in faults(path.suffix, read_text(path))]
    out = _unmeasured_apps(files, tracked, repo) + _unmeasured_pages(files, repo)
    if lines:
        more = [f"... and {len(lines) - SHOWN} more"] if len(lines) > SHOWN else []
        out.append("\n    ".join([f"{len(lines)} faults under WCAG 2.2 AAA; {DOC}:", *lines[:SHOWN], *more]))
    return out

"""Command line: ``plain-docs [--staged | --changed] [--show-pass] [--lang en|pl|auto] [PATH...]``.

PATH can be a file or a folder; a folder means each human doc in it. With no
PATH, the checker scans the current folder. Files that a human does not read
(CLAUDE.md, skills, vendored code) are skipped.

``--staged`` checks the lines a commit adds (the pre-commit gate).
``--changed`` checks the lines changed since HEAD (the Claude Code hook).
With neither, each line of each file counts.

Exit code 0 when each checked unit passes, 1 when any unit fails, 2 on bad usage.
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass
from pathlib import Path
import sys

from plain_docs import extract, glossary, passed, rules, scope


@dataclass
class Failure:
    """One unit that broke a rule, ready to print."""

    path: Path
    unit: extract.Unit
    result: rules.Result

    def line(self) -> str:
        """Format the failure as one report line."""
        failed = ", ".join(r.upper() for r in self.result.failed)
        out = f"{self.path}:{self.unit.line}: [{self.result.words:2}] {self.unit.text}   <- {failed}"
        if self.result.bad_words:
            words = ", ".join(
                f"{w} (use: {self.result.hints[w]})" if w in self.result.hints else w for w in self.result.bad_words
            )
            out += f"  words: {words}"
        return out


def _glossaries(path: Path) -> tuple[dict[str, glossary.Glossary], str]:
    config = glossary.load_config(glossary.find_config(path.resolve()))
    merged = {
        lang: glossary.builtin(lang).merge(config.extra.get(lang, glossary.Glossary())) for lang in ("en", "pl")
    }
    return merged, config.lang


def _units(path: Path, lines: set[int] | None = None) -> list[extract.Unit]:
    units = extract.units(path.read_text(encoding="utf-8", errors="replace"))
    return units if lines is None else [u for u in units if u.touches(lines)]


def _check(path: Path, units: list[extract.Unit], lang: str) -> list[rules.Result]:
    glossaries, repo_lang = _glossaries(path)
    results = rules.check_texts([u.text for u in units], glossaries, lang if lang != "auto" else repo_lang)
    for unit, result in zip(units, results, strict=True):
        result.label = unit.kind == "table cell" and not unit.text.rstrip().endswith((".", "!", "?"))
    return results


def check_file(
    path: Path,
    lang: str = "auto",
    lines: set[int] | None = None,
) -> tuple[list[extract.Unit], list[rules.Result]]:
    """Check the units of one file; with ``lines``, only units that touch them."""
    units = _units(path, lines)
    return units, _check(path, units, lang)


def failures(path: Path, lang: str = "auto", mode: str = "all") -> tuple[int, list[Failure]]:
    """Return how many units were checked and which of them fail.

    ``mode`` is ``all`` (each line), ``staged`` or ``changed`` (added lines only).
    A unit that passed in an earlier run is not parsed again.
    """
    lines = None if mode == "all" else scope.added_lines(path, staged=mode == "staged")
    if lines is not None and not lines:
        return 0, []
    units = _units(path, lines)
    known = passed.Passed(path, lang)
    new = [u for u in units if u not in known]
    if not new:
        return len(units), []
    results = _check(path, new, lang)
    known.add(u for u, r in zip(new, results, strict=True) if not r.failed)
    return len(units), [Failure(path, u, r) for u, r in zip(new, results, strict=True) if r.failed]


def collect(paths: list[Path]) -> list[Path]:
    """Expand folders to their human docs and drop files no human reads."""
    out: list[Path] = []
    for path in paths:
        if path.is_dir():
            out.extend(scope.find_docs(path))
        elif path.is_file() and scope.is_human_doc(path):
            out.append(path)
    return out


def main(argv: list[str] | None = None) -> int:
    """Run the checker on the given files and folders."""
    parser = argparse.ArgumentParser(
        prog="plain-docs",
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    parser.add_argument("paths", nargs="*", type=Path)
    parser.add_argument("--lang", choices=("auto", "en", "pl"), default="auto")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--staged", action="store_const", dest="mode", const="staged", help="lines a commit adds")
    mode.add_argument("--changed", action="store_const", dest="mode", const="changed", help="lines changed since HEAD")
    parser.add_argument("--show-pass", action="store_true", help="print passing units too")
    args = parser.parse_args(argv)
    files = collect(args.paths or [Path()])
    total_fails = 0
    for path in files:
        if args.show_pass:
            units, results = check_file(path, args.lang)
            for unit, result in zip(units, results, strict=True):
                print(Failure(path, unit, result).line() if result.failed else f"{path}:{unit.line}: ok   {unit.text}")
            checked, fails = len(units), [r for r in results if r.failed]
        else:
            checked, found = failures(path, args.lang, args.mode or "all")
            for failure in found:
                print(failure.line())
            fails = found
        total_fails += len(fails)
        if checked:
            print(f"{path}: {checked - len(fails)}/{checked} units pass")
    if total_fails:
        print(
            f"\n{total_fails} line(s) break the plain rules. Rewrite them: short words, "
            "lines of 14 words or less, active voice, subject-verb-object. "
            "See ~/src/utils/plain_docs/README.md.",
        )
    return 1 if total_fails else 0


if __name__ == "__main__":
    sys.exit(main())

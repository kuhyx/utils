"""Command line: ``plain-docs [--all] [--lang en|pl|auto] FILE...``.

Exit code 0 when every unit passes, 1 when any unit fails, 2 on bad usage.
"""

from __future__ import annotations

import argparse
from pathlib import Path
import sys

from plain_docs import extract, glossary, rules


def _glossaries(path: Path) -> tuple[dict[str, glossary.Glossary], str]:
    config = glossary.load_config(glossary.find_config(path.resolve()))
    merged = {
        lang: glossary.builtin(lang).merge(config.extra.get(lang, glossary.Glossary()))
        for lang in ("en", "pl")
    }
    return merged, config.lang


def check_file(path: Path, lang: str, *, show_all: bool) -> int:
    """Print the report for one file and return how many units fail."""
    glossaries, repo_lang = _glossaries(path)
    units = extract.units(path.read_text(encoding="utf-8", errors="replace"))
    results = rules.check_texts([u.text for u in units], glossaries, lang if lang != "auto" else repo_lang)
    fails = 0
    for unit, result in zip(units, results, strict=True):
        failed = result.failed
        fails += bool(failed)
        if failed or show_all:
            mark = "FAIL" if failed else "ok  "
            line = f"{path}:{unit.line}: {mark} [{result.words:2}] {unit.text}"
            if failed:
                line += f"   <- {', '.join(r.upper() for r in failed)}"
            if result.bad_words:
                words = ", ".join(
                    f"{w} (use: {result.hints[w]})" if w in result.hints else w for w in result.bad_words
                )
                line += f"  words: {words}"
            print(line)
    print(f"{path}: {len(units) - fails}/{len(units)} units pass")
    return fails


def main(argv: list[str] | None = None) -> int:
    """Run the checker on the given files."""
    parser = argparse.ArgumentParser(prog="plain-docs", description=__doc__)
    parser.add_argument("files", nargs="+", type=Path)
    parser.add_argument("--lang", choices=("auto", "en", "pl"), default="auto")
    parser.add_argument("--all", action="store_true", help="print passing units too")
    args = parser.parse_args(argv)
    total = sum(check_file(f, args.lang, show_all=args.all) for f in args.files)
    return 1 if total else 0


if __name__ == "__main__":
    sys.exit(main())

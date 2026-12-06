"""Check that each glossary definition follows the plain rules itself.

Usage: python scripts/check_glossary.py [en|pl]...
"""

from __future__ import annotations

import sys

from plain_docs import extract, glossary, rules


def main(langs: list[str]) -> int:
    """Print each failing definition; return 1 if any fail."""
    total = 0
    for lang in langs or ["en", "pl"]:
        bad = 0
        gloss = glossary.builtin(lang)
        entries = [(t.word, extract.clean_inline(t.means)) for t in gloss.terms.values()]
        results = rules.check_texts([m for _, m in entries], {lang: gloss, "en" if lang == "pl" else "pl": gloss}, lang)
        for (word, means), result in zip(entries, results, strict=True):
            if result.failed:
                bad += 1
                print(f"{lang} {word}: {means}  <- {', '.join(result.failed)} {result.bad_words}")
        print(f"{lang}: {len(entries) - bad} of {len(entries)} definitions pass")
        total += bad
    return 1 if total else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

"""Parse texts for the Dart checker: spaCy has no Dart runtime, so this one part stays in Python.

Each line on stdin is a question, ``{"en": [text, ...], "pl": [text, ...]}``, and
gets one line on stdout: the same keys, each with one entry per text. An entry has
``tokens`` as ``[text, lemma, norm, pos, dep, head]`` (``head`` is the place of a
token) and ``roots``, the place of the root of each sentence. It ends with stdin,
so the models load once for all the files of a commit.
"""

from __future__ import annotations

import json
import sys
from typing import TYPE_CHECKING

from plain_docs.model import nlp

if TYPE_CHECKING:
    from spacy.tokens import Doc


def _told(doc: Doc) -> dict[str, object]:
    return {
        "tokens": [[t.text, t.lemma_, t.norm_, t.pos_, t.dep_, t.head.i] for t in doc],
        "roots": [s.root.i for s in doc.sents],
    }


def main() -> int:
    """Answer each question on stdin."""
    for line in sys.stdin.buffer:
        asked: dict[str, list[str]] = json.loads(line)
        told = {lang: [_told(doc) for doc in nlp(lang).pipe(texts, batch_size=256)] for lang, texts in asked.items()}
        sys.stdout.write(json.dumps(told) + "\n")
        sys.stdout.flush()
    return 0


if __name__ == "__main__":
    sys.exit(main())

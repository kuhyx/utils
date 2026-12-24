"""The fast load gives the same parse as the model as shipped."""

from __future__ import annotations

from pathlib import Path
from typing import TYPE_CHECKING

import numpy as np
import pytest
import spacy

from plain_docs import extract, model

if TYPE_CHECKING:
    from collections.abc import Iterator

TEXTS = {
    "en": "The old man sold his small boat. The note got lost near Zzyzx, and nobody re-indexed it!",
    "pl": "Ten skrypt usuwa stare pliki z dysku. Ryba została zjedzona przez kota Mruczysława.",
}


def parse(nlp: spacy.language.Language, text: str) -> list[tuple[str, ...]]:
    return [(t.text, t.lemma_, t.norm_, t.pos_, t.dep_, str(t.is_sent_start), str(t.head.i)) for t in nlp(text)]


@pytest.fixture
def lean_home(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> Iterator[Path]:
    """Look for the lean copy in a fresh folder."""
    monkeypatch.setattr(model.sys, "prefix", str(tmp_path))
    model.nlp.cache_clear()
    yield tmp_path / "lean_models"
    model.nlp.cache_clear()


def sample(lang: str) -> str:
    readme = Path(__file__).parents[2] / "README.md"
    return TEXTS[lang] + " " + " ".join(u.text for u in extract.units(readme.read_text(encoding="utf-8")))


@pytest.mark.parametrize("lang", ["en", "pl"])
def test_same_parse_with_mapped_vectors(lang: str, lean_home: Path) -> None:
    load = np.load
    nlp = model.nlp(lang)
    assert not lean_home.exists()
    assert isinstance(nlp.vocab.vectors.data, np.memmap)
    assert np.load is load
    assert parse(nlp, sample(lang)) == parse(spacy.load(model.MODELS[lang], disable=["ner"]), sample(lang))


def test_same_parse_with_the_lean_copy(lean_home: Path) -> None:
    (lean_home / "en_core_web_lg-0.0-spacy-0.0").mkdir(parents=True)
    path = model.build_lean()
    assert [p.name for p in lean_home.iterdir()] == [path.name]  # the old copy is gone
    assert model.build_lean() == path
    lean = model.nlp("en")
    shipped = spacy.load(model.MODELS["en"], disable=["ner"])
    assert len(lean.vocab.strings) < len(shipped.vocab.strings) / 10
    assert parse(lean, sample("en")) == parse(shipped, sample("en"))

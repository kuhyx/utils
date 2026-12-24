"""Load a spaCy model fast and small enough for a commit gate on a small laptop.

As shipped, the English model costs 750 MB of memory and seconds of work for
one line, nearly all of it for its table of 685,000 word vectors. Three things
bring that to about 200 MB and one second, with the same parse:

* the vector file is mapped, so only the rows of the words in a text are read;
* the lean copy (``python -m plain_docs.model``, run by install.sh) leaves out
  the list of those 685,000 words: spaCy adds a word when a text has it. Only
  for English: the Polish lemmatizer builds its answers from that list;
* the name finder is not loaded, as no rule reads it.

Without a lean copy the full list is read, which is only slower.
"""

from __future__ import annotations

from contextlib import contextmanager
from functools import cache, partial
from importlib import import_module, metadata
import os
from pathlib import Path
import shutil
import sys
import tempfile
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from collections.abc import Iterator

    from spacy.language import Language

MODELS = {"en": "en_core_web_lg", "pl": "pl_core_news_md"}
_UNUSED = ("ner", "senter")
_WORDS = "strings.json"


def version(package: str) -> str:
    """Return the installed version of a package, or "none"."""
    try:
        return metadata.version(package)
    except metadata.PackageNotFoundError:
        return "none"


def lean_path() -> Path:
    """Return where the lean copy belongs; a new model or spaCy needs a new one."""
    name = MODELS["en"]
    return Path(sys.prefix) / "lean_models" / f"{name}-{version(name)}-spacy-{version('spacy')}"


def _full_path() -> Path:
    name = MODELS["en"]
    package = import_module(name)
    return Path(str(package.__file__)).parent / f"{name}-{version(name)}"


@contextmanager
def _vectors_stay_on_disk() -> Iterator[None]:
    """Make ``numpy.load`` map a file instead of reading it; spaCy has no switch.

    Mode "c" can never write to the file.
    """
    import numpy as np  # noqa: PLC0415  (slow import, only when a check runs)

    whole = np.load
    np.load = partial(whole, mmap_mode="c")
    try:
        yield
    finally:
        np.load = whole


@cache
def nlp(lang: str) -> Language:
    """Load the model of a language once."""
    # numpy starts one thread per core, which costs more than these few lines gain.
    os.environ.setdefault("OPENBLAS_NUM_THREADS", "1")
    import spacy  # noqa: PLC0415  (slow import, only when a check runs)

    lean = lang == "en" and lean_path().is_dir()
    with _vectors_stay_on_disk():
        return spacy.load(lean_path() if lean else MODELS[lang], exclude=list(_UNUSED))


def _link(source: Path, target: Path) -> None:
    """Copy a model as links, without the unused parts and the word list."""
    target.mkdir()
    for item in source.iterdir():
        if item.name in {*_UNUSED, _WORDS}:
            continue
        if item.name == "vocab":
            _link(item, target / item.name)
        else:
            (target / item.name).symlink_to(item)


def build_lean() -> Path:
    """Make the lean copy of the English model, unless it is there."""
    from spacy.strings import get_string_id  # noqa: PLC0415
    import srsly  # noqa: PLC0415

    target = lean_path()
    if target.is_dir():
        return target
    full = _full_path()
    strings = srsly.read_json(full / "vocab" / _WORDS)
    in_table = set(srsly.read_msgpack(full / "vocab" / "key2row"))
    labels = {label for group in srsly.read_json(full / "meta.json")["labels"].values() for label in group}
    target.parent.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=target.parent) as folder:
        made = Path(folder) / "model"
        _link(full, made)
        kept = [s for s in strings if s in labels or get_string_id(s) not in in_table]
        srsly.write_json(made / "vocab" / _WORDS, kept)
        for old in target.parent.glob(f"{MODELS['en']}-*"):
            shutil.rmtree(old)
        made.rename(target)
    return target


if __name__ == "__main__":
    sys.stdout.write(f"lean model: {build_lean()}\n")

"""Glossaries: longer words allowed on top of the word list, each with one meaning.

A glossary file looks like this::

    lang: en
    terms:
      server:
        forms: [server, servers]       # optional; the key is always allowed
        means: A server waits for requests and sends back the answers.
    names:                             # product names, tools, acronyms
      Python: Python runs scripts and apps.
    avoid:                             # common words that stay banned
      every: {use: each, why: Each says the same thing in one syllable.}

English terms match word forms. Polish terms match the base form (lemma) too,
so one entry covers every case ending.

A repo can add its own terms and names in ``.plain-docs.yaml`` at its root,
with the same ``terms`` / ``names`` / ``avoid`` keys plus an optional
``lang: en | pl | auto``.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from importlib import resources
from pathlib import Path
import re
from typing import TYPE_CHECKING, cast

import yaml

if TYPE_CHECKING:
    from collections.abc import Mapping

CONFIG_NAME = ".plain-docs.yaml"
_PL_ENDING = re.compile("(ać|ić|yć|eć|ąć|ć|[aąeęioóuy])+$")


@dataclass(frozen=True)
class Term:
    """One allowed word, its forms and its single meaning."""

    word: str
    means: str
    forms: frozenset[str]
    kind: str = "term"


@dataclass
class Glossary:
    """Terms, names and banned words for one language."""

    terms: dict[str, Term] = field(default_factory=dict)
    avoid: dict[str, dict[str, str]] = field(default_factory=dict)
    forms: dict[str, Term] = field(default_factory=dict)

    def add(self, term: Term) -> None:
        """Add a term and index all of its forms."""
        self.terms[term.word] = term
        for form in term.forms:
            self.forms[form] = term

    def lookup(self, *candidates: str) -> Term | None:
        """Find the term behind any of the given forms or lemmas."""
        for candidate in candidates:
            term = self.forms.get(candidate.lower())
            if term is not None:
                return term
        return None

    def lookup_stem(self, word: str) -> Term | None:
        """Match a Polish case ending the lemmatizer missed: "narzędziu" -> "narzędzie".

        The stem is the form minus its last vowels (and the verb ending "ć"); the
        word may add at most four letters to it.
        """
        lower = word.lower()
        for form, term in self.forms.items():
            stem = _PL_ENDING.sub("", form)
            if len(stem) >= 4 and lower.startswith(stem) and len(lower) - len(stem) <= 4:  # noqa: PLR2004
                return term
        return None

    def merge(self, other: Glossary) -> Glossary:
        """Return a new glossary with the other one's entries on top."""
        merged = Glossary()
        for source in (self, other):
            for term in source.terms.values():
                merged.add(term)
            merged.avoid.update(source.avoid)
        return merged


def _parse(raw: Mapping[str, object]) -> Glossary:
    glossary = Glossary()
    terms = cast("dict[str, object]", raw.get("terms") or {})
    for word, entry in terms.items():
        if isinstance(entry, str):
            means, forms = entry, [word]
        else:
            data = cast("dict[str, object]", entry)
            means = str(data["means"])
            forms = [str(f) for f in cast("list[object]", data.get("forms") or [word])]
        glossary.add(Term(word, means, frozenset({word.lower(), *(f.lower() for f in forms)})))
    names = cast("dict[str, object]", raw.get("names") or {})
    for name, means in names.items():
        glossary.add(Term(name, str(means), frozenset({name.lower()}), kind="name"))
    avoid = cast("dict[str, dict[str, str]]", raw.get("avoid") or {})
    glossary.avoid = {k.lower(): v for k, v in avoid.items()}
    return glossary


def load_text(text: str) -> Glossary:
    """Parse glossary YAML."""
    raw = yaml.safe_load(text) or {}
    return _parse(cast("dict[str, object]", raw))


def builtin(lang: str) -> Glossary:
    """Load the shared glossary that ships with the tool."""
    path = resources.files("plain_docs") / "data" / f"glossary_{lang}.yaml"
    return load_text(path.read_text(encoding="utf-8"))


def find_config(start: Path) -> Path | None:
    """Find the nearest repo config at or above a path."""
    for folder in [start, *start.parents] if start.is_dir() else start.parents:
        candidate = folder / CONFIG_NAME
        if candidate.is_file():
            return candidate
        if (folder / ".git").exists():
            return None
    return None


@dataclass
class RepoConfig:
    """Repo-local settings: forced language and extra glossaries."""

    lang: str = "auto"
    extra: dict[str, Glossary] = field(default_factory=dict)
    root: Path | None = None  # the folder that holds the config
    exclude: list[str] = field(default_factory=list)  # globs, from root


def load_config(path: Path | None) -> RepoConfig:
    """Read a repo config; terms apply to both languages unless split."""
    if path is None:
        return RepoConfig()
    raw = cast("dict[str, object]", yaml.safe_load(path.read_text(encoding="utf-8")) or {})
    config = RepoConfig(
        lang=str(raw.get("lang", "auto")),
        root=path.parent,
        exclude=[str(g) for g in cast("list[object]", raw.get("exclude") or [])],
    )
    shared = _parse(raw)
    for lang in ("en", "pl"):
        per_lang = cast("dict[str, object]", raw.get(lang) or {})
        config.extra[lang] = shared.merge(_parse(per_lang))
    return config

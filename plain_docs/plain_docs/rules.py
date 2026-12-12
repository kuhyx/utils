"""The four rules, for English and Polish.

1. WORDS    English: a one-syllable form of a top-10k word ("wait" is in
            the top 10k, so "waits" passes too).
            Polish: a form of a top-10k word with at most three syllables.
            Polish verbs almost never fit in one syllable, and two made
            common words like "pytanie" and "zasady" fail (kuhy, 2026-12-06).
            Glossary terms and names pass in both, at any length.
2. LENGTH   fewer than 15 words.
3. PASSIVE  no passive voice, read from the parser's labels.
4. SVO      the main verb has a subject on its left and an object on its right.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from functools import cache
from importlib import resources
import re
from typing import TYPE_CHECKING

from plain_docs.extract import PLACEHOLDER, iter_words

if TYPE_CHECKING:
    from spacy.language import Language
    from spacy.tokens import Doc, Span, Token

    from plain_docs.glossary import Glossary

MAX_WORDS = 14
MAX_SYLLABLES = {"en": 1, "pl": 3}
MODELS = {"en": "en_core_web_lg", "pl": "pl_core_news_md"}
RULES = ("words", "length", "passive", "svo")

_SUBJ = {"nsubj", "csubj", "expl"}
_OBJ = {"dobj", "obj", "iobj", "dative", "ccomp", "xcomp"}
_VERB_POS = {"VERB", "AUX"}
_PL_VOWELS = "aąeęioóuy"
_PL_GLIDE = re.compile(f"i(?=[{_PL_VOWELS}])")
_PL_VOWEL = re.compile(f"[{_PL_VOWELS}]")
_PL_LETTERS = re.compile("[ąćęłńóśźżĄĆĘŁŃÓŚŹŻ]")
_EN_HINTS = frozenset(
    "the is are and of it for on with that this you your be by at as an or not "
    "from can will was were has have its it's if when which how what".split(),
)
_PL_HINTS = frozenset(
    "nie się jest że na dla jak co ten ta są czy przez po od ale lub oraz gdy "
    "jeśli już tylko też bo tak ma być który która które jego jej ich".split(),
)


@cache
def _wordlist(name: str) -> frozenset[str]:
    path = resources.files("plain_docs") / "data" / name
    return frozenset(path.read_text(encoding="utf-8").split())


@cache
def nlp(lang: str) -> Language:
    """Load the spaCy model for a language once."""
    import spacy  # noqa: PLC0415  (slow import, only when a check runs)

    return spacy.load(MODELS[lang], disable=["ner"])


def pl_syllables(word: str) -> int:
    """Count Polish syllables: one per vowel, but i before a vowel only softens."""
    return len(_PL_VOWEL.findall(_PL_GLIDE.sub("", word.lower())))


def detect_lang(text: str) -> str:
    """Guess the language of one unit: Polish letters or Polish small words win."""
    if _PL_LETTERS.search(text):
        return "pl"
    words = [w.lower() for w in iter_words(text)]
    pl = sum(w in _PL_HINTS for w in words)
    en = sum(w in _EN_HINTS for w in words)
    return "pl" if pl > en else "en"


@dataclass
class Result:
    """The verdict on one unit."""

    text: str
    lang: str
    words: int
    bad_words: list[str] = field(default_factory=list)
    hints: dict[str, str] = field(default_factory=dict)
    passive: bool = False
    svo: bool = True
    # A table cell with no end mark (PASS, none, a tech name) is a label, not a
    # sentence: only the length rule applies to it.
    label: bool = False

    @property
    def failed(self) -> list[str]:
        """Names of the rules this unit breaks."""
        if self.label:
            return [] if self.words <= MAX_WORDS else ["length"]
        checks = {
            "words": not self.bad_words,
            "length": self.words <= MAX_WORDS,
            "passive": not self.passive,
            "svo": self.svo,
        }
        return [rule for rule in RULES if not checks[rule]]


def _word_ok(token: Token, lang: str, glossary: Glossary) -> bool:
    text = token.text
    if text == PLACEHOLDER or not any(ch.isalpha() for ch in text):
        return True
    lower = text.lower()
    if glossary.lookup(lower, token.lemma_, token.norm_) is not None:
        return True
    if lang == "pl" and glossary.lookup_stem(lower) is not None:
        return True
    if lang == "en":
        if lower.startswith("'") or lower == "n't":
            return True  # the tail of a contraction; its head gets checked
        if lower in _wordlist("words_en.txt") or token.norm_.lower() in _wordlist("words_en.txt"):
            return True
        # Any form of a top-10k word, if that form is one syllable: "waits", "fills".
        return lower in _wordlist("words_en_one_syllable.txt") and token.lemma_.lower() in _wordlist(
            "words_en_top.txt",
        )
    in_list = (
        lower in _wordlist("words_pl_forms.txt")
        or token.lemma_.lower() in _wordlist("words_pl_lemmas.txt")
        or _pl_stem_match(lower)
    )
    return in_list and pl_syllables(lower) <= MAX_SYLLABLES["pl"]


_PL_ENDING = re.compile("(ać|ić|yć|eć|ąć|ć|[aąeęioóuy])+$")
_PL_MIN_STEM = 4
_PL_MAX_TAIL = 3


@cache
def _pl_stems() -> frozenset[str]:
    """Stems of the top Polish lemmas: "lista" -> "list", "pisać" -> "pis"."""
    stems = (_PL_ENDING.sub("", lemma) for lemma in _wordlist("words_pl_lemmas.txt"))
    return frozenset(s for s in stems if len(s) >= _PL_MIN_STEM)


def _pl_stem_match(word: str) -> bool:
    """Catch a case ending the lemmatizer missed: "listą" -> "lista"."""
    return any(word[: len(word) - tail] in _pl_stems() for tail in range(1, _PL_MAX_TAIL + 1))


def _dep(token: Token) -> str:
    return token.dep_.split(":")[0]


def has_svo(sent: Span) -> bool:
    """Main verb has a subject on its left and an object on its right."""
    root = sent.root
    if root.pos_ not in _VERB_POS or any(_dep(c) == "cop" for c in root.children):
        return False
    verbs: list[Token] = []
    todo = [root]
    while todo:  # the root plus every verb in its "and" chain
        verb = todo.pop()
        verbs.append(verb)
        todo += [c for c in verb.children if _dep(c) == "conj" and c.pos_ in _VERB_POS]
    subjects = [c for c in root.children if _dep(c) in _SUBJ]
    objects = [c for v in verbs for c in v.children if _dep(c) in _OBJ]
    if not objects:  # "X helps you start": spaCy hangs "you" on "start" as its subject
        objects = [
            g
            for v in verbs
            for c in v.children
            if _dep(c) == "ccomp"
            for g in c.children
            if _dep(g) in _SUBJ
        ]
    return bool(subjects and objects and subjects[0].i < root.i < max(o.i for o in objects))


def _is_passive(doc: Doc) -> bool:
    return any(t.dep_.endswith("pass") for t in doc)


def check_doc(text: str, doc: Doc, lang: str, glossary: Glossary) -> Result:
    """Apply all four rules to one parsed unit."""
    result = Result(text=text, lang=lang, words=sum(1 for _ in iter_words(text)))
    for token in doc:
        if not _word_ok(token, lang, glossary):
            result.bad_words.append(token.text)
            hint = glossary.avoid.get(token.text.lower()) or glossary.avoid.get(token.lemma_.lower())
            if hint:
                result.hints[token.text] = hint.get("use", "")
    result.passive = _is_passive(doc)
    result.svo = all(has_svo(s) for s in doc.sents)
    return result


def check_texts(texts: list[str], glossaries: dict[str, Glossary], lang: str = "auto") -> list[Result]:
    """Check many units; each one gets its own language unless one is forced."""
    langs = [detect_lang(t) if lang == "auto" else lang for t in texts]
    results: list[Result | None] = [None] * len(texts)
    for code in ("en", "pl"):
        idx = [i for i, unit_lang in enumerate(langs) if unit_lang == code]
        if not idx:
            continue
        docs = nlp(code).pipe((texts[i] for i in idx), batch_size=256)
        for i, doc in zip(idx, docs, strict=True):
            results[i] = check_doc(texts[i], doc, code, glossaries[code])
    return [r for r in results if r is not None]

"""Rules, glossaries and extraction, against sentences with a known verdict."""

from __future__ import annotations

from pathlib import Path

import pytest
import yaml

from plain_docs import cli, extract, glossary, rules

GLOSSARIES = {lang: glossary.builtin(lang) for lang in ("en", "pl")}


def failed(text: str, lang: str = "auto") -> list[str]:
    return rules.check_texts([text], GLOSSARIES, lang)[0].failed


@pytest.mark.parametrize(
    ("text", "expected"),
    [
        ("The old man sold his small boat.", []),
        ("The boat was sold by the old man.", ["passive", "svo"]),
        ("The note got lost.", ["passive", "svo"]),
        ("Run the app on your phone.", ["svo"]),
        ("This app is a tool.", ["svo"]),
        ("It lives in a box.", ["svo"]),
        ("These links help you start.", []),
        ("Bob adds, lists, reads, and drops notes from the shell.", []),
        ("If you have not set that path, it picks Bob.", []),
        ("The cat that I saw ate the fish.", []),
        ("The server waits for requests from each client.", ["svo"]),
        ("A server takes requests and sends back what they ask for.", []),
        ("The cat ate the fish that the old man left on the long low wall.", ["length"]),
        ("The application crashed the computer.", ["words"]),
    ],
)
def test_english(text: str, expected: list[str]) -> None:
    assert failed(text, "en") == expected


@pytest.mark.parametrize(
    ("text", "expected"),
    [
        ("Kot ma rybę.", []),
        ("Ryba została zjedzona przez kota.", ["words", "passive", "svo"]),
        ("To jest kot.", ["svo"]),
        ("Mam kota.", ["svo"]),  # no subject: the rule wants it said out loud
        ("Ten skrypt usuwa stare pliki z dysku.", []),
        ("Słowo mówi nam, że rzecz przyjdzie później.", []),
        ("Przeprowadzona konsultacja psychologiczna.", ["words", "svo"]),
        ("Aplikacja daje dwa sposoby pracy z tą listą.", []),  # "listą" by stem; "sposoby" has 3 syllables
        ("Aplikacja przechowuje listę.", ["words"]),  # "przechowuje" has 4 syllables
    ],
)
def test_polish(text: str, expected: list[str]) -> None:
    assert failed(text, "pl") == expected


def test_language_is_picked_per_unit() -> None:
    assert rules.detect_lang("Kot zjadł rybę.") == "pl"  # Polish letters
    assert rules.detect_lang("The cat ate the fish.") == "en"
    assert rules.detect_lang("Ten kod ma dwa pliki.") == "pl"


def test_polish_syllables() -> None:
    assert rules.pl_syllables("się") == 1
    assert rules.pl_syllables("nie") == 1
    assert rules.pl_syllables("działa") == 2
    assert rules.pl_syllables("w") == 0


def test_glossary_term_passes_in_any_polish_case() -> None:
    assert failed("Polecenie mówi narzędziu, co ma zrobić.", "pl") == []


@pytest.mark.parametrize("lang", ["en", "pl"])
def test_each_definition_follows_the_rules(lang: str) -> None:
    terms = list(GLOSSARIES[lang].terms.values())
    texts = [extract.clean_inline(t.means) for t in terms]
    results = rules.check_texts(texts, GLOSSARIES, lang)
    bad = {t.word: r.failed for t, r in zip(terms, results, strict=True) if r.failed}
    assert bad == {}


def test_avoid_list_gives_a_hint() -> None:
    result = rules.check_texts(["You check every flag."], GLOSSARIES, "en")[0]
    assert result.hints == {"every": "each"}


def test_extract_kinds_and_code() -> None:
    text = (
        "# A title here\n\nFirst line. Second `code` line.\n\n- a list item\n\n"
        "| a cell | `only code` |\n|---|---|\n\n```sh\nrun it  # the run starts\n```\n"
    )
    got = [(u.kind, u.text) for u in extract.units(text)]
    assert got == [
        ("heading", "A title here"),
        ("sentence", "First line."),
        ("sentence", "Second Bob line."),
        ("sentence", "a list item"),
        ("table cell", "a cell"),
        ("code comment", "the run starts"),
    ]


def test_extract_fence_closes_only_on_its_own_kind() -> None:
    # CommonMark: a fence closes on the same char, at least as long, with no
    # info string. A ```bash line inside a ```` block is code, not a toggle;
    # treating it as one turned the rest of that block into "prose".
    text = (
        "Intro here.\n\n````\n```bash\nsudo ~/x/install.sh  # we run it\n```\n"
        "still code\n````\n\n~~~\n```\n~~~\n\nOut here.\n"
    )
    got = [(u.kind, u.text) for u in extract.units(text)]
    assert got == [
        ("sentence", "Intro here."),
        ("code comment", "we run it"),
        ("sentence", "Out here."),
    ]


def test_extract_unclosed_fence_runs_to_the_end() -> None:
    got = [(u.kind, u.text) for u in extract.units("Top line.\n\n```\nno close\n")]
    assert got == [("sentence", "Top line.")]


def test_extract_paths_and_curly_quotes() -> None:
    assert extract.clean_inline("Edit ~/x/y.json and don’t stop") == "Edit Bob and don't stop"


def test_repo_config_adds_terms(tmp_path: Path) -> None:
    (tmp_path / ".git").mkdir()
    (tmp_path / ".plain-docs.yaml").write_text(
        "terms:\n  spektakl: Spektakl daje ludziom sztukę na scenie.\n", encoding="utf-8"
    )
    doc = tmp_path / "README.md"
    doc.write_text("Teatr gra spektakl w każdą środę.\n", encoding="utf-8")
    assert cli.main([str(doc)]) == 0


def test_cli_fails_on_bad_doc(tmp_path: Path, capsys: pytest.CaptureFixture[str]) -> None:
    doc = tmp_path / "README.md"
    doc.write_text("The boat was sold by the old man.\n", encoding="utf-8")
    assert cli.main([str(doc)]) == 1
    assert "PASSIVE" in capsys.readouterr().out


def test_own_readme_passes(capsys: pytest.CaptureFixture[str]) -> None:
    readme = Path(__file__).resolve().parents[2] / "README.md"
    assert cli.main([str(readme)]) == 0, capsys.readouterr().out


def test_own_repo_terms_pass() -> None:
    root = Path(__file__).resolve().parents[2]
    config = glossary.load_config(root / ".plain-docs.yaml")
    merged = {lang: GLOSSARIES[lang].merge(config.extra[lang]) for lang in ("en", "pl")}
    raw = (root / ".plain-docs.yaml").read_text(encoding="utf-8")
    data = yaml.safe_load(raw)
    lines = [t["means"] for t in data["terms"].values()] + list(data["names"].values())
    results = rules.check_texts(lines, merged, "en")
    assert [(line, r.failed) for line, r in zip(lines, results, strict=True) if r.failed] == []


def test_table_label_cells_skip_the_sentence_rules(tmp_path: Path) -> None:
    # A cell with no end mark is a label (PASS, none, a long tech name), not a
    # sentence: only the length rule holds. Before this, no row of a status
    # table could be edited, since PASS has no subject and no object.
    (tmp_path / ".git").mkdir()
    doc = tmp_path / "README.md"
    doc.write_text(
        "| app | state |\n|---|---|\n"
        "| crdt_sync request queue | PASS |\n"
        "| the data was synchronised by it. | none |\n"
        "| " + "one " * 15 + "| none |\n"
    )
    _, fails = cli.failures(doc)
    got = [(f.unit.text, f.result.failed) for f in fails]
    assert got == [
        ("the data was synchronised by it.", ["words", "passive", "svo"]),
        ("one " * 14 + "one", ["length"]),
    ]

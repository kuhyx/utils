"""Pull prose units (sentences, headings, list items, table cells) out of docs.

Code is exempt from the rules, so fenced blocks, `inline spans`, URLs and bare
file names collapse to one placeholder word. Comments inside fenced blocks are
prose: a reader reads them.
"""

from __future__ import annotations

from collections.abc import Iterator
from dataclasses import dataclass
import re

# Code spans parse as a proper noun in both English and Polish, and the word
# rule skips it. One word, so a span still counts toward sentence length.
PLACEHOLDER = "Bob"

WORD_RE = re.compile(r"[^\W\d_]+(?:'[^\W\d_]+)?")

_FILE_EXT = (
    "py|md|sh|json|yaml|yml|toml|ts|tsx|js|dart|txt|gd|html|css|lock|png|svg"
    "|pdf|csv|sql|rst|cfg|ini|conf|service|desktop|apk|zip|log|db"
)
_INLINE = (
    (re.compile(r"!\[[^\]]*\]\([^)]*\)"), ""),  # images
    (re.compile(r"\[([^\]]*)\]\([^)]*\)"), r"\1"),  # links -> link text
    (re.compile(r"\[([^\]]*)\]\[[^\]]*\]"), r"\1"),  # reference links
    (re.compile(r"`[^`\n]+`"), PLACEHOLDER),  # code spans
    (re.compile(r"<?https?://[^\s>)]+>?"), PLACEHOLDER),  # bare urls
    (re.compile(r"<[^>\n]+>"), " "),  # html tags
    (re.compile(rf"(?<![\w/])[~\w.-]*[/\w-]+\.(?:{_FILE_EXT})\b"), PLACEHOLDER),
    (re.compile(r"(?<![\w])(?:~|\.{1,2})?/[\w./~-]+"), PLACEHOLDER),  # bare paths
    (re.compile(r"(?<![\w*])(\*\*|__|\*|_)(?=\S)(.+?)(?<=\S)\1(?![\w*])"), r"\2"),  # emphasis
)
_SENTENCE_SPLIT = re.compile(r"(?<=[.!?])\s+(?=[\"(\[*_A-ZĄĆĘŁŃÓŚŹŻ0-9]|" + PLACEHOLDER + ")")
# Fences: any indent (lists nest them), then 3+ backticks or tildes. A block
# closes only on the same char, at least as long, with nothing after it.
_CODE_FENCE = re.compile(r"\s*(`{3,}|~{3,})(.*)$")
_CODE_COMMENT = re.compile(r"(?:^|\s)(?:#|//|--)\s+(.*)$")
_HEADING = re.compile(r"#{1,6}\s")
_LIST_ITEM = re.compile(r"([-*+]|\d+[.)])\s+")
_TABLE_RULE = re.compile(r"^\|?[\s:|-]+\|?$")
_RST_UNDERLINE = re.compile(r"^([=\-~^\"'`#*+])\1{2,}$")
_FRONT_MATTER = re.compile(r"\A---\n.*?\n---\n", re.DOTALL)
_HTML_COMMENT = re.compile(r"<!--.*?-->", re.DOTALL)


@dataclass(frozen=True)
class Unit:
    """One prose unit and the lines it spans in the file."""

    kind: str
    text: str
    line: int
    end: int = 0  # last line; 0 means the unit sits on one line

    @property
    def last(self) -> int:
        """Return the last line of the unit."""
        return self.end or self.line

    def touches(self, lines: set[int]) -> bool:
        """Tell whether any line of the unit is in the set."""
        return any(n in lines for n in range(self.line, self.last + 1))


def clean_inline(line: str) -> str:
    """Strip markup from one line and collapse code to the placeholder."""
    line = line.replace("’", "'").replace("‘", "'")
    for pattern, repl in _INLINE:
        line = pattern.sub(repl, line)
    return line


def has_prose(text: str) -> bool:
    """Tell whether a unit holds at least one word that is not code."""
    return any(w != PLACEHOLDER for w in WORD_RE.findall(text))


def _split(text: str) -> list[str]:
    return [s.strip() for s in _SENTENCE_SPLIT.split(text) if s.strip()]


class _Reader:
    """Walk a file line by line and gather units."""

    def __init__(self) -> None:
        self.units: list[Unit] = []
        self.para: list[str] = []
        self.para_line = 0
        self.para_end = 0

    def add(self, kind: str, text: str, line: int, end: int = 0) -> None:
        if has_prose(text):
            self.units.append(Unit(kind, text.strip(), line, end))

    def flush(self) -> None:
        # A sentence keeps the span of its whole paragraph: a change to any
        # line of the paragraph re-checks each sentence in it.
        if self.para:
            for sentence in _split(" ".join(self.para)):
                self.add("sentence", sentence, self.para_line, self.para_end)
        self.para = []

    def push(self, text: str, line: int) -> None:
        if not self.para:
            self.para_line = line
        self.para_end = line
        self.para.append(text)

    def prose_line(self, raw: str, number: int) -> None:
        stripped = clean_inline(raw).strip()
        if not stripped or _RST_UNDERLINE.match(stripped):
            self.flush()
        elif _HEADING.match(stripped):
            self.flush()
            self.add("heading", re.sub(r"^#+\s*", "", stripped).rstrip("#").strip(), number)
        elif stripped.startswith("|"):
            self.flush()
            if not _TABLE_RULE.match(stripped):
                for cell in stripped.strip("|").split("|"):
                    self.add("table cell", cell, number)
        elif _LIST_ITEM.match(stripped):
            self.flush()
            self.push(_LIST_ITEM.sub("", stripped, count=1), number)
        elif stripped.startswith(">"):
            self.push(stripped.lstrip("> "), number)
        else:
            self.push(stripped, number)


def _closes(match: re.Match[str], fence: str) -> bool:
    """Whether a fence line closes the block that ``fence`` opened."""
    run = match.group(1)
    return run[0] == fence[0] and len(run) >= len(fence) and not match.group(2).strip()


def units(text: str) -> list[Unit]:
    """Return every prose unit of a markdown or rst file, in order."""
    text = _FRONT_MATTER.sub(lambda m: "\n" * m.group(0).count("\n"), text)
    text = _HTML_COMMENT.sub(lambda m: "\n" * m.group(0).count("\n"), text)
    reader = _Reader()
    fence = ""  # the open block's fence run; empty outside code
    for number, raw in enumerate(text.splitlines(), start=1):
        match = _CODE_FENCE.match(raw)
        if match and not fence and not (match.group(1)[0] == "`" and "`" in match.group(2)):
            reader.flush()
            fence = match.group(1)
        elif match and fence and _closes(match, fence):
            fence = ""
        elif fence:
            match = _CODE_COMMENT.search(raw)
            if match:
                reader.add("code comment", clean_inline(match.group(1)), number)
        else:
            reader.prose_line(raw, number)
    reader.flush()
    return reader.units


def iter_words(text: str) -> Iterator[str]:
    """Yield the words of a unit; contractions count as one word."""
    yield from WORD_RE.findall(text)

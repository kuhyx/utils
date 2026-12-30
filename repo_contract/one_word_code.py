"""Shown texts in code: which call and which argument each string literal sits in (rule: one_word.py).

A line regex misses a text that an app hands to a helper of its own, or picks with `? :`. So this walks the source
once, keeps the open brackets, and knows for each literal its call (`Text`) and its argument (`tooltip`). In a file
that builds screens (`ui`) each text counts unless its place says it is not painted; elsewhere only a known place does.
"""

from __future__ import annotations

import re
from collections.abc import Callable, Iterator
from typing import NamedTuple

from repo_contract.one_word_count import HOLE


class Shown(NamedTuple):
    """One text on the screen."""

    line: int
    text: str


_TOKEN = re.compile(
    r"(?P<block>/\*.*?\*/)|(?P<slash>//[^\n]*)|(?P<hash>\#[^\n]*)"
    r"|(?P<raw>\b[rR](?:'''.*?'''|\"\"\".*?\"\"\"|'[^'\n]*'|\"[^\"\n]*\"))"
    r"|(?P<long>'''|\"\"\")|(?P<quote>['\"`])|(?P<open>[(\[{])|(?P<shut>[)\]}])|(?P<comma>[,;])",
    re.DOTALL,
)
_CALLEE = re.compile(r"([\w.]*\w)\s*(?:<[\w<>?, .]*>)?\s*$")
_ARGUMENT = re.compile(r"""^\s*(?:const\s+)?["']?([\w-]+)["']?\s*(?::(?!:)|=(?!=|>))""")
_SWITCH = re.compile(r"\b(?:switch|when)\s*\([^{}]*\)\s*$")  # its arms are texts of the argument it stands in
_ASSIGNED = re.compile(r"([\w.\]\[]+)\s*(?::\s*\w*\s*)?=\s*$")  # also `HINT := ` and `hint: string = `

# Arguments a widget paints, in any call.
PAINTED = re.compile(
    r"(?!commit|debugLabel)(?:\w*(?:[tT]itle|[tT]ooltip|[hH]int|[lL]abel|[mM]essage|[cC]aption|[hH]eadline|[hH]eading|[pP]laceholder)"
    r"|text|word|helperText|errorText|prefixText|suffixText|counterText|body|detail|summary|note|tip)$"
)
SPOKEN = re.compile(r"^spoken$|^App(?:Tap|DayCell|Dot|Photo|Pill\.icon)\.label$|[sS]emantic|[aA]11y|[aA]ria|contentDescription|content_desc|accessib")
UNSEEN = re.compile(  # arguments that name a thing for the code
    r"(?:\w*(?:[kK]ey|[iI]d|[pP]ath|[uU]rl|[uU]ri|[nN]ame|[fF]amily(?:Fallback)?|[aA]sset|[pP]attern|[fF]ormat|[sS]chema|[tT]ype"
    r"|[pP]rompt|[sS]ql|[rR]eason|[sS]lug|[lL]ocale|[cC]lass|[sS]tyle)|debugLabel|restorationId|package|_?source|code|kind"
    r"|commit_?[mM]essage|query|where|orderBy|command|args|headers|env|fontFeatures|charset|encoding|mime|skip|show|d|viewBox|className|rel"
    r"|(?:\w+\.)+(?:why|reason))$"
)
# Calls that paint nothing: what they say goes to a log, a caller, a server or a screen reader.
SILENT = re.compile(
    r"(?:.*(?:Exception|Error|Failure|Key|Regex|RegExp|Uri|Channel|Semantics|Logger|Request|Response|Process|File|Path"
    r"|Directory|Option|Query|(?:set|add|get|[qQ]uest|[hH]ttp)Header|Prompt|Schema|Pragma|Deprecated|Test|Group|Parser|DateFormat|JsonKey|ToolAnnotations|FastMCP))$"
    r"|(?:.*\.)?log\w*(?:Warning|Error|Event|Info)$|.*Log\.event$|(?:.*\.)?(?!show|open)[a-z]\w*Log$"
    r"|(?:.*\.)?put_?[fF]ile\w*$|.*Error\.\w+$"  # the message of a commit, and `ArgumentError.value`
    r"|(?:.*\.)?(?:log|_log|print|debugPrint|_?warn_once|warn|warning|info|debug|error|exception|severe|fine|assert\w*|throwError"
    r"|require|check|run|exec|execute|executemany|prepare|rawQuery|rawInsert|query|select|add_argument|add_parser|parse"
    r"|contains|startsWith|endsWith|startswith|endswith|split|replaceAll|replace|indexOf|test|group|describe|it|expect"
    r"|if|while|removesuffix|removeprefix|fail|matches|match|invokeMethod|getenv|get|compile|sub|search|findall|echo|write|writeln|exit|matchMedia"
    r"|delete_file|postMessage|stringify|querySelector|querySelectorAll|getElementById|addEventListener|setAttribute|setProperty|customStatement|reason|tool|resource)$"
)
BUILDERS = re.compile(  # calls that paint what they are given first, whatever its name
    r"(?:.*\.)?(?:setText|setTitle|setMessage|setHint|setContentTitle|setContentText|setSubText|setTicker|bigText"
    r"|setBigContentTitle|setSummaryText|addAction|makeText|showToast|showError|showInfo|toast|alert|confirm|showinfo"
    r"|showerror|showwarning|askyesno|askokcancel|wm_title|setWindowTitle|setToolTip|setPlaceholderText|set_text"
    r"|set_label|set_title|set_tooltip_text|osd_message|_?notify|set_status|_?show_(?:error|message|status)"
    r"|notify-send|create_text|add_button|set_tooltip)$"
)
FIELDS = re.compile(
    r"(?:.*\.)?(?:textContent|innerText|innerHTML|text|Text|title|hint|tooltip_text|hint_tooltip|placeholder_text"
    r"|PlaceholderText|placeholder|dialog_text|ok_button_text"
    r"|(?:[A-Z]+_)*(?:HINT|TITLE|LABEL|TOOLTIP|CAPTION|PLACEHOLDER|FOOTER)S?)$"
)
_STATEMENT = re.compile(r"^\s*(?:import|export|part|from|library|package|use|throw|raise|extends|case)\b")
_KEY = re.compile(r"\s*(?:\]?\s*[:=](?!=)|\)?\s*=>|->|\])")  # what follows a literal that picks, not one that is painted
_SCRIPT = re.compile(r"=>\s*\{|\bdocument\.\w+\(")  # a piece of JavaScript in a string
_PLAIN_HOLE = re.compile(r"""\{[^{}\n'"`]*\}""")
_NAME_HOLE = re.compile(r"\$[A-Za-z_]\w*")


class _Literal(NamedTuple):
    end: int
    text: str
    holes: list[tuple[int, int]]


def _literal(src: str, at: int, mark: str) -> _Literal:
    """The literal that opens with `mark` before `at`; each `$x`, `{x}` or `${...}` in it becomes HOLE."""
    out: list[str] = []
    holes: list[tuple[int, int]] = []
    while at < len(src):
        char = src[at]
        if src.startswith(mark, at):
            return _Literal(at + len(mark), "".join(out), holes)
        if char == "\n" and len(mark) == 1 and mark != "`":
            break
        if char == "\\":
            out.append(" " if src[at + 1 : at + 2] in "nt" else src[at + 1 : at + 2])
            at += 2
        elif src.startswith("${", at):
            depth, start = 1, at + 2
            at = start
            while at < len(src) and depth:
                depth += {"{": 1, "}": -1}.get(src[at], 0)
                at += 1
            holes.append((start, at - 1))
            out.append(HOLE + "\n" * src.count("\n", start, at))
        elif (char == "{" and (hole := _PLAIN_HOLE.match(src, at))) or (char == "$" and (hole := _NAME_HOLE.match(src, at))):
            at = hole.end()
            out.append(HOLE)
        else:
            out.append(char)
            at += 1
    return _Literal(at, "".join(out), holes)


def _paints(call: str, argument: str, before: str, ui: bool) -> bool:
    """Does the place of a literal put it on the screen?"""
    if SPOKEN.search(argument) or SPOKEN.search(f"{call}.{argument}") or SILENT.match(call) or _STATEMENT.match(before):
        return False
    if field := _ASSIGNED.search(before):
        return bool(FIELDS.match(field[1])) or (ui and not UNSEEN.match(field[1]) and not SPOKEN.search(field[1]))
    if argument:
        return bool(PAINTED.match(argument)) or (ui and not UNSEEN.match(argument))
    return ui or bool(BUILDERS.match(call))


def shown(src: str, *, ui: bool, hashes: bool = False, page: Callable[[str], Iterator[Shown]] | None = None) -> Iterator[Shown]:
    """Every painted literal. `hashes`: `#` opens a comment; `page` reads a literal that is a piece of HTML."""
    stack: list[list] = [["", 0, ""]]  # [call, where the current argument starts, the name a list stands under]
    at, wait, ended = 0, None, 0  # `wait`: a text whose other half may follow
    unseen = -1  # where a text ended that is not painted; its other half is not either
    line, counted = 1, 0  # `line` is the line at `counted`: a data file has 80,000 texts, so no count starts at the top again
    while token := _TOKEN.search(src, at):
        kind, start, at = token.lastgroup, token.start(), token.end()
        if (kind == "hash" and not hashes) or (kind == "slash" and hashes):
            at = start + 1
        elif kind in ("block", "slash", "hash"):
            if not src[stack[-1][1] : start].strip():  # a comment before an argument is no part of its name
                stack[-1][1] = at
        elif kind == "open":
            callee = _CALLEE.search(src, max(0, start - 80), start) if token[0] == "(" else None
            outer = stack[-1]
            # a list, a pair or a switch hands its texts to the call around it; a block or a map starts afresh
            keeps = token[0] == "[" or (token[0] == "(" and not callee) or bool(_SWITCH.search(src[outer[1] : start]))
            # so does a map given to a log
            keeps = keeps or (token[0] == "{" and bool(SILENT.match(outer[0])) and not src[outer[1] : start].strip())
            head = _ARGUMENT.match(src[outer[1] : start]) if keeps else None
            name = head[1] if head else outer[2] if keeps else ""
            stack.append([outer[0] if keeps else callee[1] if callee else "", at, name])
        elif kind == "shut":
            if len(stack) > 1:
                stack.pop()
        elif kind == "comma":
            stack[-1][1] = at
        elif kind in ("quote", "long"):
            line, counted = line + src.count("\n", counted, start), start
            at, text, holes = _literal(src, at, token[0])
            call, since, under = stack[-1]
            before = src[since:start]
            if text == "notify-send":
                stack[-1][0] = text
                continue
            if page and "</" in text:
                yield from (Shown(line + hit.line - 1, hit.text) for hit in page(f">{text}<"))
                for left, right in holes:
                    up = src.count("\n", 0, left)
                    yield from (Shown(up + n, t) for n, t in shown(src[left:right], ui=False, page=page))
                continue
            key = _KEY.match(src[at : at + 12])
            if wait and re.fullmatch(r"\s*\+?\s*", src[ended:start]) and not (key and "->" in key[0]):  # 'two ' 'halves' are one text
                wait, ended = Shown(wait.line, wait.text + text), at
                continue
            if wait:
                yield wait
                wait = None
            if unseen >= 0 and re.fullmatch(r"\s*\+?\s*", src[unseen:start]):
                unseen = at
                continue
            unseen = -1
            named = _ARGUMENT.match(before)
            if (not key or "?" in before) and not _SCRIPT.search(text):
                if _paints(call, named[1] if named else under, before, ui):
                    wait, ended = Shown(line, text), at
                else:
                    unseen = at
    if wait:
        yield wait

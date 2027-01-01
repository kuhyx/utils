# Copyright (c) 2026 Krzysztof Rudnicki
"""The Python twin for ``twin_test.dart``: one call for each JSON line.

The name of a call picks the function; the answer is its result, or the words
of its error. A call that needs docker finds a fake one on its PATH.
"""

from __future__ import annotations

import csv
import dataclasses
import html
import io
import json
import os
from pathlib import Path
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).parents[2] / "sql_drills"))

import sql_drills as sd
from sql_drills import _dialect, _lc_problem, _lc_tables, _lcnorm, _normalize, _sandbox

ERRORS = (
    sd.DialectError,
    sd.DrillKindError,
    sd.EngineError,
    sd.NoExamplesError,
    sd.ProblemUnavailableError,
    sd.SpecError,
    sd.UnknownDrillError,
)

# psql of the real twin gets the input of its parent; here that is the requests.
_run = subprocess.run


def _without_input(*args: object, **rest: object) -> object:
    if rest.get("input") is None:
        rest.pop("input", None)
        rest["stdin"] = subprocess.DEVNULL
    return _run(*args, **rest)


subprocess.run = _without_input


def plain(value: object) -> object:
    """A result as JSON: a dataclass is an object of its fields."""
    if dataclasses.is_dataclass(value) and not isinstance(value, type):
        return {
            f.name: plain(getattr(value, f.name)) for f in dataclasses.fields(value)
        }
    if isinstance(value, dict):
        return {key: plain(item) for key, item in value.items()}
    if isinstance(value, list | tuple):
        return [plain(item) for item in value]
    return value


def statement(text: str, dialect: str) -> object:
    """A statement with the schema of each example."""
    problem = sd.parse_problem(text)
    schemas = [_lc_problem.schema_sql(problem, ex, dialect) for ex in problem.examples]
    return [plain(problem), schemas]


def whole(env: dict[str, str], words: list) -> object:
    """A call of the package with the variables of a made-up user."""
    os.environ.clear()
    os.environ.update(env)
    name, *args = words
    if name == "start":
        return sd.ensure_running(0, dialect=args[0])
    if name == "problem":
        return sd.run_problem(args[0], args[1], args[2], fetch=lambda slug, d: slug + d)
    return getattr(sd, name)(*args)


CALLS = {
    "canon": _lcnorm.canon,
    "results": lambda e, a, d, o, s: _lcnorm.compare_results(
        e, a, d, ordered=o, subset=s
    ),
    "compare": _normalize.compare,
    "grid": _normalize.clean_grid,
    "rows": _normalize.parse_rows,
    "text": _lc_tables.to_text,
    "unescape": html.unescape,
    "csv": lambda text: list(csv.reader(io.StringIO(text))),
    "statement": statement,
    "meta": _sandbox.has_meta_command,
    "literal": _dialect.literal,
    "name": _dialect.quote_ident,
    "type": _dialect.sql_type,
    "postgres": _dialect.to_postgres,
    "check": _dialect.check,
    "whole": whole,
}


def answer(name: str, args: list) -> object:
    """The result of one call."""
    try:
        return plain(CALLS[name](*args))
    except ERRORS as error:
        return {"error": error.args[0]}


for line in sys.stdin:
    request, *arguments = json.loads(line)
    print(json.dumps(answer(request, arguments)), flush=True)

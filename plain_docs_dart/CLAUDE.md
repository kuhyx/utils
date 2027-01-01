# plain_docs (Dart)

Dart twin of `../plain_docs`: do docs for humans use plain words? `../plain_docs/README.md` says what the rules are. `scripts/plain_docs.sh` (the command and the commit hook) and `scripts/plain_docs_hook.sh` (the hook of Claude Code, started by `hook_gate.py`) run this one, compiled by `scripts/dart_gate.sh`; `UTILS_GATE=python` runs the Python one, and so does a machine without dart.

- spaCy has no Dart runtime. `parse.dart` starts `plain_docs/plain_docs/parse_worker.py` in `plain_docs/.venv`: one JSON line per file, one answer line, one worker per run. All rules are in Dart.
- `Parser.close` must cancel the answers: a paused stream keeps the program alive forever.
- `extract.dart`: the units of a doc. `rules.dart`: the four rules. `glossary.dart`: word lists that ship and the repo config. `scope.dart`: which files and which lines. `passed.dart`: what passed before, so a run where all did starts no Python.
- `PLAIN_DOCS_HOME` is the folder `plain_docs` (word lists, worker, venv); the launchers set it, as the compiled program lives in `~/.cache`. `PLAIN_DOCS_PYTHON` names another Python.

Other than Python, on purpose:

- No parser, a parser that breaks and a broken repo config are one line and exit code 1, not a traceback.
- `--help` is shorter.
- A key of a repo config that is no text (`on:`, `12:`) is read as text; Python breaks on it.

Change a rule? Change it in both, until the Python one is deleted.

## Commands

- test: `dart test` (`test/python_twin_*_test.dart` share the work: they run the Python twin on 80 random repos; `SEED=n TWIN_CASES=n` gives others). It needs `plain_docs/install.sh` once.

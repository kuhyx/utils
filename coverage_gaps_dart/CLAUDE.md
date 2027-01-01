# coverage_gaps (Dart)

`bin/coverage_gaps.dart` is the Dart twin of `../coverage_gaps`: a coverage report in, the lines and branches that no test reached out. `../coverage_gaps/bin/coverage-gaps` starts it through `scripts/dart_gate.sh`; the Python code is the way back: no dart, or `UTILS_GATE=python`.

- `report.dart`: finds the format and reads lcov, Cobertura, JaCoCo and coverage.py JSON. `gap.dart`: joins the records of one file. `render.dart`: Markdown and JSON. `cli.dart`: the words and the exit code (0 covered, 1 gaps, 2 unreadable).

Other than Python, on purpose:

- A byte order mark at the start is skipped; Python refuses the report.
- A JSON list with something else than whole numbers in it is a broken report (2); Python stops with a traceback and 1, which reads as "gaps".
- The reason after `malformed <format> report <path>:` is in its own words.
- XML: an unknown prefix, an attribute that is there twice, and U+FFFD in a name are let through.

Change a rule? Change it in both, until the Python one is deleted.

## Commands

- test: `dart test` (`test/twin_test.dart` runs both on random reports; `SEED=n ROUNDS=n` give others)

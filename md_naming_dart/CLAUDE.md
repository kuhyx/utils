# md_naming (Dart)

Dart twin of the Python gate `../md_naming`: fails when a markdown file is not `README`, `CLAUDE*` or `DOCS*`, and on every `TODO*.md`. `scripts/check_md_naming.sh` runs this one, compiled by `scripts/dart_gate.sh`; `UTILS_GATE=python` runs the Python one, and so does a machine without dart.

- `lib/src/rules.dart`: the names, and the trees that are left alone. `lib/src/check.dart`: the walk, the question to git, the report.
- It holds the folder list and the walk of `../file_length` too: no other gate used them.
- Better than Python once: git quotes a name like `é.md`, and Python then misses that it is ignored.
- Change a rule? Change it in both, until the Python one is deleted.

## Commands

- test: `dart test` (`test/python_twin_test.dart` also runs the Python twin on 2000 random files)

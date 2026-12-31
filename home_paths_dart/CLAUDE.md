# home_paths (Dart)

Dart twin of the Python gate `../home_paths`: fails when code builds a path under `~` that `~` may not contain. `scripts/check_home_paths.sh` runs this one, compiled by `scripts/dart_gate.sh`; `UTILS_GATE=python` runs the Python one, and so does a machine without dart.

- `lib/src/patterns.dart`: the ways to spell a home path. `lib/src/check.dart`: what passes, the walk, the report.
- A line with `home-paths: allow` passes.
- Change a rule? Change it in both, until the Python one is deleted.

## Commands

- test: `dart test` (`test/python_twin_test.dart` also runs the Python twin on 4000 random files)

# utils_scripts (Dart)

The scripts of this repo that hold logic: `deploy`, `test_all`, `test_changed`, `run_subproject_tests`, `provision_firebase_android`. `scripts/<name>.sh` starts each one through `scripts/dart_gate.sh`. The shell code in that script is the way back: no dart, or `UTILS_GATE=python`.

- `bin/` has one line per script, `lib/src/` one file per script. `shell.dart` holds what they share: run a program, take what it says, stop with an exit code. `versions.dart` is `sort -V`.
- The checkout comes in `UTILS_HOME`, as the compiled program lives in `~/.cache`. `test_changed` is the exception: it works in the checkout that it is started in.
- A new released library needs its line in `deploy.dart` and in `scripts/deploy.sh`; the twin test reads the list of the shell one.

Change a script? Change it in both, until the shell one is deleted.

## Commands

- test: `dart test` (cold about 26 s; before the split by script, 52 s; `test/shell_twin_*_test.dart` share the scripts of `twin.dart`, which runs both on random checkouts, with programs that only note how they were called; `SEED=n TWIN_CASES=n` gives others). `scripts/tests/test_deploy_check_tag.py` runs `deploy.sh` itself

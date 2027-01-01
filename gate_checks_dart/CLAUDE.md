# gate_checks (Dart)

Four small commit checks in one package: `check_no_binaries`, `check_no_crdt_sync_override`, `check_no_gms_signin`, `check_subproject_scope`. Each `scripts/<name>.sh` starts its program here through `scripts/dart_gate.sh`. The shell code in that script is the way back: no dart, or `UTILS_GATE=python`.

- `binaries.dart`, `override.dart`, `signin.dart`, `scope.dart`: one check each, arguments in, exit code out.
- `glob.dart`: a line of `.binary-allowlist` matches as `case $name in $glob)` of bash does, so `*` takes slashes and a backslash quotes.
- `check_subproject_scope` gets the checkout in `UTILS_HOME`, as the compiled program lives in `~/.cache`.

Other than the shell, on purpose:

- A file name that is no UTF-8 stops the check with an error; it does not pass.
- A lock or gradle file that cannot be read is exit code 2; the shell reads it as empty.

Change a rule? Change it in both, until the shell one is deleted.

## Commands

- test: `dart test` (`test/shell_twin_test.dart` runs both on random files; `SEED=n TWIN_CASES=n` gives others). `scripts/tests/test_check_no_gms_signin.py` runs the script itself

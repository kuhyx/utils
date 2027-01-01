# gate_stamp (Dart)

The receipt of the local gate: `check`, `write`, `full`, `step`, `steps`. `scripts/gate_stamp.sh` starts it through `scripts/dart_gate.sh`. The shell code in that script (with `gate_stamp_run.sh`, `gate_stamp_inputs.sh`, `gate_stamp_hooks.py`) is the way back: no dart, or `UTILS_GATE=python`.

- `commands.dart`: one function per command. `steps.dart`: the steps side by side, and their logs. `inputs.dart`: the key of `.gate-inputs`. `hooks.dart`: the manual-stage ids. `store.dart`: the records and their lock.
- Both versions share `gate-stamp`, `gate-steps`, `gate-green` and `gate-logs` in the common git folder, so the formats, the keys (byte for byte) and the `flock(2)` locks on `*.lock` must stay the same. `File.lock` of Dart is another kind of lock and does not see them.
- `steps` starts its own program again, as `step <id>`. The checkout comes in `UTILS_HOME` (for `gate_cap/fit.sh`), as the compiled program lives in `~/.cache`.

Other than the shell, on purpose:

- A config that cannot be read gives one line, not a Python traceback.
- Old logs go before the folder of this tree is made; the shell can delete the folder that it is about to use.

Change a rule? Change it in both, until the shell one is deleted.

## Commands

- test: `dart test` (cold about 42 s; before the split in two files, 49 s; `test/shell_twin_*_test.dart` share the cases of `twin.dart`, which runs both on two copies of a random repo; `SEED=n TWIN_CASES=n` gives others). `scripts/tests/test_gate_stamp*.py` run the script itself

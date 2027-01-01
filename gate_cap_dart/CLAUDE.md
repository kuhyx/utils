# gate_cap (Dart)

`bin/fit.dart` is the Dart twin of `../gate_cap/fit.sh`: it runs the tests of a change for as long as a commit gate can afford. `fit.sh` starts it through `scripts/dart_gate.sh`; the shell code in it is the way back: no dart, or `UTILS_GATE=python`.

- `fit.dart`: the time and the command. `judge.dart`: what the output of a stopped run is worth.
- `timeout` of coreutils ends the command, as in the shell. `GATE_CAP_HOME` names the folder of `gate_budget.py`, because a compiled program does not know where the repo is.
- `gate_budget.py` stays Python: pytest loads it. `gate_cap.sh` and `install.sh` stay shell: they start `systemd-run` and put the hooks in place.

Other than the shell, on purpose: Ctrl-C and SIGTERM end the command at once; the shell waits for it first.

A command that ends with code 125 runs a second time, in the shell code: `dart_gate.sh` says "no compiled gate" with that code.

Change a rule? Change it in both, until the shell one is deleted.

## Commands

- test: `dart test` (`test/twin_test.dart` runs both on random output; `SEED=n ROUNDS=n` give others; `test/shell_tests_test.dart` runs `../gate_cap/tests/test_fit.sh` both ways)

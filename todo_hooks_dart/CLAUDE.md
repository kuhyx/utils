# todo_hooks (Dart)

Dart twin of `../todo_hooks`: wires git to the todo app. `../todo_hooks/README.md` says what each command does. `scripts/todo_hooks.sh` runs this one, compiled by `scripts/dart_gate.sh`; `UTILS_GATE=python` runs the Python one, and so does a machine without dart.

- `lib/todo_hooks.dart`: picks the command. `closer`, `sweep`, `trust_command`, `import_pr` and `session_start` in `lib/src` are the five of them.
- `client.dart`: the MCP talk with the server. `check_run.dart`: a `done_check` in its own process group, so its time limit ends all of it.
- A `done_check` runs only if `trust.dart` finds its hash in the trust file. Keep it so: cloud sessions can add notes.
- Hooks fail open: no server, no token or no `gh` is one warning and exit 0.

Other than Python, on purpose:

- An odd answer of the server or `gh` is a warning, not a traceback.
- Redirects are not followed, so the token goes nowhere else.
- `sweep -h` says the usage once, not twice.

Change a rule? Change it in both, until the Python one is deleted.

## Commands

- test: `dart test` (`test/python_twin_test.dart` also runs the Python twin on 40 random cases; `SEED=n TWIN_CASES=n` gives others)

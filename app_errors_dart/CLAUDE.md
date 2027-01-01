# app_errors (Dart)

Dart twin of the Python package `../app_errors`: same signatures, same state file, same board reports, same requests to the database. What it is for and why stays in the docstrings there and in `../README.md`. The command `../app_errors/app-errors.sh` runs it compiled; `UTILS_GATE=python` runs the Python one.

`ingest` reads the database and the spool, merges by signature into `~/.local/state/app-errors-ingest/state.json` and writes `~/.local/state/app-errors/<app>.json` for the board of todoImplementer. That state is the only copy of old reports: a test never writes to it, it passes its own `Paths`.

Open tickets carry the signature ids. A change to `lib/src/signature.dart` renames them, so do not change what is hashed.

An `RtdbException` names the method and the path, never the address: the sign-in token is in it.

Differences from Python, on purpose; each of the first five loses or blocks reports there:

- The spool files are deleted after the state is saved, not before.
- A `.ingesting` file that a dead run left is read first, not overwritten. The new file of that app waits for the next run.
- A spool line that is not UTF-8 does not stop the run.
- The state is read after the network, so a `resolve` made meanwhile stays.
- A state file with broken rows stops the run before it takes anything in.
- A list or an object where a text belongs is hashed as JSON, not as a Python `repr`. No app sends one.

A new rule goes into both twins in one commit; `test/twin_test.dart` fails if they differ.

## Commands

- test: `dart test` (cold about 22 s; before the tests were compiled, 100 s; `test/twin_test.dart` runs random reports through both twins; `SEED` and `ROUNDS` change them)
- run: `dart run app_errors ingest --no-rtdb`

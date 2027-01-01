# feedback_inbox (Dart)

Dart twin of the Python package `../feedback_inbox`: same tasks, same markers, same requests to the todo app. What it does and why stays in `../feedback_inbox/README.md`. The command `../feedback_inbox/feedback-inbox.sh` runs it compiled; `UTILS_GATE=python` runs the Python one. Both take the same flock(2) lock, so they can run side by side.

A test never talks to the live todo app and never touches a real bundle in `~/data`: it makes real tasks for kuhy. Use `Paths.under(temp)`, whose server is a closed port, and the fakes in `test/support.dart`.

Differences from Python, on purpose:

- A bundle whose name is a day that does not exist fails alone; in Python it stops the whole run.
- If systemd does not take a new watch list, the files are deleted, so the next sweep tries again. Python finds them written, and the new game is never watched.
- An answer that breaks off or is not UTF-8 fails that bundle, not the run.

A new rule goes into both twins in one commit; `test/twin_test.dart` fails if they differ.

## Commands

- test: `dart test` (`test/twin_test.dart` gives random bundles to both twins; `SEED` and `ROUNDS` change them)
- run: `dart run feedback_inbox sync`

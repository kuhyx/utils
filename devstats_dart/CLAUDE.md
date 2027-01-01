# devstats (Dart)

Dart twin of `../devstats`: same command line, same tables, same warnings, same page and the same `DOCS-comparison.md`. It only reads the repos.

`bin/devstats.dart` is the program; `../devstats/run.sh` and `python -m devstats` run it compiled, `UTILS_GATE=python` runs the Python one. The environment variable `DEVSTATS_DOC` names the file of `--write`, because a compiled program does not know where the repo is; without it, it is `devstats/DOCS-comparison.md` in the current folder.

Differences from Python, on purpose:

- A repo whose refs or log git cannot read is a warning and left out; Python ends with a traceback.
- A commit subject or a file name may hold the sign `\x1e`.
- A page or doc that cannot be written is one line and exit code 1.
- So is a PC without git.

A new rule goes into both twins in one commit; the twin tests fail if they differ. So does a change to the exclude list or to the help.

## Commands

- test: `dart test` (cold about 33 s; before the split in six compiled files, 54 s; `test/twin_*_test.dart` share the cases of `twin.dart`, which makes repos in a folder of its own; `SEED` and `ROUNDS` change them, `SHOW=1` prints the exit codes, `LIVE=1` also compares both twins on `~/src`).

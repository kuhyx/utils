# omniroute_offload (Dart)

Dart twin of the Python package `../omniroute_offload`: same questions, same privacy rules, same care of the gateway. Four programs: `free-llm` (`lib/src/ask.dart`), `free-llm-read-hook` and `free-llm-check-dir` (`hook.dart`), `omniroute-gateway` (`cli.dart`, with `health`, `update`, `combo`, `docker`, `notify`). `class Gateway` holds the names, the log and the clock of one gateway and is passed everywhere.

`privacy.dart` decides what may leave this PC: what cannot be found out counts as a no, and nothing turns the credential check off.

A test never talks to the live gateway (port 20128), to docker, or to the real caches. Use `World` in `test/support.dart`: a home with fake `docker`, `gh` and `notify-send`. `/usr/bin` must stay off its PATH: a fake that does not start let the real docker make a container once.

Differences from Python, on purpose:

- `free-llm` exits with 3 if the gateway does not answer in time, answers something that is no chat answer, or the key file is missing. Python crashes.
- Input that is not UTF-8 is read, with marks for the bad bytes.
- The memory of what GitHub said is written in one step, and a broken entry is asked anew.
- If git fails for another reason than "not a git repository", the file is refused. Python lets a file in `/tmp` through, also out of a repo of another owner.
- A docker that hangs or is not there is a failure with a notice, not a crash.
- An empty `notify_id` counts as none. Python then never shows a popup again.
- A row of `order.tsv` that cannot be read is skipped; Python crashes.
- A backup that breaks off is deleted whatever broke it. State files are written in one step.
- A provider whose answer has no `content` is logged in: it only ran out of tokens.

A new rule goes into both twins in one commit; `test/twin_test.dart` fails if they differ.

## Commands

- test: `dart test` (`test/twin_test.dart` gives random gateways to both twins; `SEED` and `ROUNDS` change them)
- run: `dart run omniroute_offload:free_llm "question"`

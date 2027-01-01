# game_recording (Dart)

Dart twin of `../game_recording`: same commands, same words, same exit codes, same command lines for gpu-screen-recorder, ffmpeg and mpv, same `rec.json` and `events.json`. What it does and why stays in `../game_recording/README.md`.

A game has an entry program of one line, `exit(await runGameRecording(arguments, config));`, with its own `Config` and `MomentMap`. `test/twin_program.dart` is an example.

`supervise.dart` runs the game and `recorder.dart` the recorder beside it, `finalize.dart` and `timeline.dart` make the moments, `library.dart` lists and plays. Trouble with the recording never changes the exit code of the game.

A test never reaches the real screen: its `PATH` is only the fakes of `test/fakes/` and a few links (`fakePrograms`), its `DISPLAY` is `:99`. Keep it so.

The game starts through `env --default-signal=PIPE`: Dart ignores SIGPIPE and a child would inherit that.

Differences from Python, on purpose:

- A field `kind` or `label` of a telemetry entry crashes Python; here the moment keeps its own.
- No `xdotool`, or one that takes over 10 s, means no window. Python crashes.
- A game that does not start ends with 127 and the words of `env`.
- The timer of `--max-seconds` ends with the game. Python waits for it.
- `--fps` below 1 and `wrap` without a command are bad arguments (2).
- Broken files are one line and exit code 1, not a traceback.
- Recordings with the same time sort by name.
- The last line of ffmpeg's stderr is in the message.
- A chapter copy that fails leaves no `.ffmeta` behind.

A new rule goes into both twins in one commit; the twin tests fail if they differ.

## Commands

- test: `dart test` (`test/twin_test.dart` gives random specs, telemetry and films to both twins, `SEED` and `ROUNDS` change them; `test/wrap_test.dart` plays 23 made-up games under both, `SHOW=1` prints what they say). The Python twin needs only `/usr/bin/python3`.

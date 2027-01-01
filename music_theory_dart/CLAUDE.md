# music_theory (Dart)

Dart twin of `../music_theory`: same commands, same words, same exit codes, same manifests, and **the same WAV bytes**. What it does and why stays in `../music_theory/README.md` and `../music_theory/DOCS-article-walkthrough.md`.

numpy has no Dart twin, so its parts are here by hand: `random.dart` (PCG64 with its seeding) and `ziggurat.dart` (tables for normal numbers) give its random numbers bit for bit, `fourier.dart` its FFT of any length. Order of the sums matters: a changed order changes the last bit of a sample, and that can change a byte of the WAV file.

`sfx_presets*.dart` are data, like the scores of `../music_theory/examples`. A changed number changes sounds that games ship; their `MANIFEST.json` has the sha256 of each.

`musicTheoryVersion` is in every manifest and is that of the Python twin. Change it in both, and only when the bytes of a sound change.

Differences from Python, on purpose:

- A broken recipe, a file that is not there and an unknown demo are one line on stderr and exit code 1, not a traceback.
- A seed of a recipe over 64 bits is refused, and so are digits of other scripts.
- Names of waves, filters and drums are enums, so an unknown one cannot be made in code.
- Numbers of `analysis.dart` may differ in the last digits.

A new rule goes into both twins in one commit; the twin tests fail if they differ.

## Commands

- test: `dart test` (`test/twin_test.dart` gives random theory, signals, sound effects, recipes, scores and command lines to both twins; `SEED` and `ROUNDS` change them, `SHOW=1` prints how many files were good ones). The Python twin runs in `uv` with numpy 2.5.5.
- render: `dart run bin/music_theory.dart sfx --out DIR`

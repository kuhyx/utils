# Unified design system (Dart)

Dart twin of `../unified-design-system/scripts`: same command lines, same reports, same pixels. Tokens, drawings and spec pages stay there: they are data.

Six programs in `bin/`: `palette_check`, `ramp_check`, `structural_check`, `conformance`, `logo_check`, `make_logo_sheet`. The scripts of the same names in `../unified-design-system/scripts` run them compiled, `UTILS_GATE=python` runs the Python ones. The environment variable `UNIFIED_DESIGN_SYSTEM` names the folder `unified-design-system`, because a compiled program does not know where the repo is; without it, it is the one in the current folder. The two logo programs need `rsvg-convert`.

`lib/src/palette_map.dart` and `structural_map.dart` are the tables of `palette_map.py` and `structural_map.py`.

Differences from Python, on purpose:

- A source that is missing or is not UTF-8, a picture that cannot be written and a PC without `rsvg-convert` are one line and exit code 1; Python ends with a traceback.
- A picture must have a name that ends with `.png`; Pillow takes other formats by their ending.
- The PNG files have other bytes, about a tenth more. The pixels are the same.
- The reasons for broken XML or JSON are in other words.
- Entities that a drawing defines for itself are not read.

A new rule or token goes into both twins in one commit; the twin tests fail if they differ.

## Commands

- test: `dart test` (`test/twin_*_test.dart` share the cases of `twin.dart`, which edits copies of the real sources and makes repos and drawings in a folder of its own; `SEED` and `ROUNDS` change them, `SHOW=1` prints the exit codes)

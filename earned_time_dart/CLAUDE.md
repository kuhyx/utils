# earned_time (Dart)

Dart twin of the Python package `../earned_time` 0.25 and later: same signed ledgers, same rules, same answers. The rules and their reasons stay in `../earned_time/README.md` and its `DOCS-*.md`. Delete `../earned_time` only when no app imports it.

```dart
final library = EarnedTime(focus: null);      // paths, clock, lock and log can be replaced in tests
library.earnersFor(day);                      // the registry of a day
library.doneToday(leetcode, ledger, keyFile); // bool?; null: could not check
library.creditUnits(tutor, ledger, keyFile, day);   // int?
library.progressMap(day, home, keyFile);      // shares for part of a day
library.maturity(cs2, ledger, keyFile);       // how far to trust a gate
library.resolve({'workout': 1}, day: day);    // gaming minutes and the shutdown hour
```

- `focus` gives the focus project of a day. Null acts as "no project" and is logged once: an app that must follow a project has to pass a reader.
- Everything pure (ladder, quota, year pace) is a top-level function; everything that reads a file or a clock is an extension on `EarnedTime`.
- Where Python raises on a row (a `nan` time, a list as `entry_id`), this pays nothing for that row and goes on.
- A new rule goes into both twins in one commit, until Python is gone; `test/twin_test.dart` fails if they differ.
- `pubspec_overrides.yaml` (not in git) points `python_compat` at `../python_compat_dart` until its tag is on origin.

## Commands

- test: `dart test` (`test/twin_test.dart` compares every day and 400 random homes with live Python)
- run: `dart run earned_time maturity [--json] [--day DAY]`

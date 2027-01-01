# freedays (Dart)

Dart twin of the Python package `../freedays`: same pool, same signed trail, same sync, same command. The rules and their reasons stay in `../freedays/README.md`. Delete `../freedays` only when no app imports it.

```dart
if (await FreeDays().isFreeDay()) return;     // a gate; one local file, never throws
await FreeDays().mark(day, reason: 'rest');   // throws a FreeDayException
isWorkday(day);                               // Tuesday to Thursday
```

- `package:freedays/day_pool.dart` is what the pool shares with `../sickdays_dart`: `DayPool` with its file, signed trail, sync and command line. It knows no rule.
- Tests pass a `directory`, a `clock` and `isSickDay`, so they never reach the real pools.

Differences from Python, on purpose:

- The sick-day check reads the file of `sickdays` itself, so it also works where that package is not installed.
- `mark` and `release` refuse on a broken pool file. Python writes a new pool over it.
- `sync` reads the file again after the network and merges, so a day marked meanwhile stays.
- A lost or broken pool starts again from the copy of this device on the server, and the broken file stays as `free_days.json.broken`. Python pushes an empty pool over that copy.

A new rule goes into both twins in one commit; the twin tests fail if they differ.

## Commands

- test: `dart test` (cold about 15 s; before the split in four compiled files, 68 s; `test/twin_*_test.dart` share the 1500 random commands that `twin.dart` runs on both twins)
- run: `dart run freedays status`

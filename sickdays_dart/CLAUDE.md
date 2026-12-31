# sickdays (Dart)

Dart twin of the Python package `../sickdays`: same pool, same signed trail, same sync, same command. The rules and their reasons stay in `../sickdays/README.md` and `../sickdays/DOCS-sync.md`. Delete `../sickdays` only when no app imports it.

```dart
if (await SickDays().standsDown(Locker.diet)) return;   // a gate; one local file, never throws
await SickDays().add(day, keep: {Locker.book});         // throws a SickDayException
await SickDays().setKept(day, {});                      // the state keeps its own clock
```

- `Locker` names are wire format: the phone and Python write the same ones.
- A malformed `keep` keeps every locker; a broken pool has no sick day. Both mean that the locks apply.
- File, trail, sync and command line come from `package:freedays/day_pool.dart`.
- `sickdays gui` starts the program `sickdays-picker`, a Flutter package of its own.
- Tests pass a `directory`, a `clock` and `isFreeDay`, so they never reach the real pools.

Difference from Python, on purpose: `add` refuses when the file of the free-day pool is broken. Python reads it as "no free day" and adds the day.

A new rule goes into both twins in one commit; `test/twin_test.dart` fails if they differ.

## Commands

- test: `dart test` (`test/twin_test.dart` runs 1500 random commands on both twins)
- run: `dart run sickdays list`

# holds (Dart)

Dart twin of the Python package `../holds` (contract v1, rules and data file in `../holds/README.md`). Both use the same file, byte for byte, so apps can move one at a time. Delete `../holds` only when no app imports it.

```dart
final holds = Holds();               // or Holds(file: ..., log: ..., clock: ...)
holds.active(now: t);                // Hold?; a corrupt file gives null and a log line: fails closed
holds.covers('diet-guard');          // bool; v1: every gate
holds.nextChange();                  // DateTime?
holds.add(start, end, 'why, 10+ chars');  // throws HoldsException on a ratchet breach
holds.remove(id);                    // only before it starts
```

- Wall-clock times sit in UTC `DateTime`s inside the package (`lib/src/wall.dart`), so the clock changes give what Python's naive `datetime` gives. The public getters are local times.
- Stricter than Python once: a file that is not UTF-8 fails closed; there Python raises.

## Commands

- test: `dart test` (`test/python_twin_test.dart` also runs the Python twin on the same files)

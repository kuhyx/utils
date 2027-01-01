# focus_project (Dart)

Dart twin of the Python package `../focus_project`: same registry, same activity lines, same evidence, same signed ledger. The rules and their reasons stay in `../focus_project/README.md`. Delete `../focus_project` only when no app imports it.

```dart
final projects = FocusProjects(log: print);   // the files of this user
projects.standsDown('leetcode', today);       // a gate; never throws, a broken registry keeps it on
projects.active(today);                       // Project?; RegistryException for a broken registry
await projects.status(today);                 // minutes, bank, milestones; toJson() is the dict of Python
await projects.recordActivity('timer', 'checkin');
await projects.harvest();                     // pays the minutes into the ledger; false if something failed
```

`FocusProjects` only holds the files and the clock. What it can do is in extensions, one file per concern: `edit.dart` (create, update, end, trips), `minutes.dart`, `ledger.dart` and `harvest.dart`, `milestones.dart` and `evidence.dart`, `status.dart`, `open.dart`. Tests pass the files and a `clock`, so they never reach the real data.

`../earned_time_dart` does not know this package. An app that uses both hands the project over itself:

```dart
final project = projects.active(day);
if (project != null) {
  FocusProject(
    start: project.start,
    dailyMinutes: project.dailyOn(day),
    replaces: project.replaces.toSet(),   // as Python: not replacesOn(day)
  );
}
```

Differences from Python, on purpose:

- A registry that is not UTF-8 keeps the gate on. Python's `stands_down` raises there.
- A harvest reads the registry once, and asks the browser tracker once per day.
- A `test_at` with a time zone is refused when the registry is read, not when it is first compared.
- The phone check is the `phoneCheck` argument, in place of `register_source`.

A new rule goes into both twins in one commit; the twin tests fail if they differ.

## Commands

- test: `dart test` (cold about 12 s; before the split in four files, 67 s; `test/twin_*_test.dart` share the 3000 random calls that `twin.dart` makes on both twins; `SEED` and `ROUNDS` change them)
- run: `dart run focus_project:harvest`, `dart run focus_project:open --no-site`

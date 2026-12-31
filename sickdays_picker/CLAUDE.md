# sickdays_picker (Flutter, Linux)

The window of the sick-day pool, port of `../sickdays/sickdays/gui` (Tk). `sickdays gui` of `../sickdays_dart` starts it as the program `sickdays-picker`. The rules of the pool are in `../sickdays_dart`; here is only the window. Delete the Tk one only when no app imports `sickdays.gui`.

```dart
final writer = SickDayWriter(SickDays());                       // one per program
KeepPanel(day: day, writer: writer, onSaved: (entry) {...});    // a lock app embeds this
await writer.idle;                                              // before the program ends
```

- No words on the window, only icons and ISO dates (`test/window_test.dart` checks). Words are semantics labels; reasons go to the log.
- `KeepPanel` opens no route, dialog or window, so it works on the full screen of a lock.
- `onSaved(null)` means saved without a change: nothing was written.
- A write while a sync runs is refused with an hourglass, else the sync could overwrite it. Closing the window waits for that sync.
- `DayBlock` lists why a day cannot be written, each with its icon.
- The window class is `sickdays`, as in `../sickdays/sickdays.desktop`.
- `SickDayWriter(sync:)` and `PickerApp(onClose:)` are there for tests; the test binding swallows a real exit.

Differences from the Tk window, on purpose: a day cell has the look of the phone (a wash, a line around today), and the panel goes under the month in a narrow window.

## Commands

- test: `flutter test`
- run: `flutter run -d linux` (it uses the real pool; set `HOME` to a temporary folder to try things)
- install: `./install.sh`

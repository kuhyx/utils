# gatelock_window (Flutter, Linux on X11)

The window of a lock app. The logic and the hold on the screen are in `../gatelock_dart`; this package exports them too. It replaces the Tk half of `../gatelock`, whose `README.md` has the reasons for the rules. No lock app uses it yet, and a lock app switches only in its own note.

```dart
void main() => runLock(errors, (run) async {
  final window = GateWindow(screen: GtkXScreen(), arbiter: arbiter);
  run.show(window, GateApp(window: window, surface: buildSurface));
  await window.open();      // waits for its turn, then takes the screen
  await window.closed;      // after window.close(), from a button or a signal
  return 0;                 // the exit code
});
```

- One popup window lies over all monitors, with a surface per monitor. Python has one window per monitor; here they share their state.
- The runner must make a popup window and not show it, as `linux/runner/my_application.cc` does. Dart shows it.
- GTK needs X before Dart starts, so the starter calls `waitForXServer`.
- Give all surfaces one `TextEditingController`, so that each shows what is typed.
- Tab stays on its monitor. When that one is unplugged, the keys go to the same field on another.
- A failure never ends the lock: `window.failed` is set, and the app shows a mark.
- `onClose` has 10 s. After that the screen is given back in any case.
- `suspend` and `resume` are for study mode; `showStrip` shows what is left of it.
- `GateScroll` is the fallback for a surface that is too tall, and logs it. Every screen must fit 1366x768: check that in a widget test.
- Buttons, colours and headings come from `design_system`. Sizes come from `GateTheme`.
- The escape form is not here: each app has its own, over `EscapeTracker`.

## The demo

`gatelock-demo APP RANK [--hard]` is a stand-in lock for tests. It refuses to start without `GATELOCK_RUNTIME_DIR`. Start it on a hidden X server only.

## Commands

- test: `flutter test`
- build the demo: `flutter build linux --release`

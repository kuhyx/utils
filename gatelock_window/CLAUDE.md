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
- The runner must draw without waiting for the monitor, as `linux/runner/no_wait.cc` does. Else each frame waits up to 2 s while the monitors sleep, on the thread that runs Dart.
- `vblank_mode=0` alone is not enough: X then flips the full-screen window without waiting, and the nouveau driver hung on that (Xid 56, 2027-01-01: the session was lost). Composite must redirect the window, so that X copies it. Copy `no_wait.*` whole, with its two calls.
- GTK needs X before Dart starts, so the starter calls `waitForXServer`.
- Give all surfaces one `TextEditingController`, so that each shows what is typed.
- Tab stays on its monitor. When that one is unplugged, the keys go to the same field on another.
- A failure never ends the lock: `window.failed` is set, and the app shows a mark.
- `onClose` has 10 s. After that the screen is given back in any case.
- `suspend` and `resume` are for study mode; `showStrip` shows what is left of it. `StripContent.drawn` is for a strip with the app's own widget, such as buttons.
- `suspend(held: true)` is for a lock whose other program takes the screen: the text consoles stay shut until `freeConsoles`.
- `GateScroll` is the fallback for a surface that is too tall, and logs it. Every screen must fit 1366x768: check that in a widget test.
- A surface is zoomed to its monitor (`zoomOf`: 2 on 4K, 1.33 on 1440p, 1 up to 1080p), so it always lays out for about 1080p. `GATELOCK_UI_DENSITY` turns this off and sets `GateTheme.density`.
- Buttons, colours and headings come from `design_system`. Sizes come from `GateTheme`.
- The escape form is not here: each app has its own, over `EscapeTracker`.

## The demo

`gatelock-demo APP RANK [--hard]` is a stand-in lock for tests. It refuses to start without `GATELOCK_RUNTIME_DIR`. Start it on a hidden X server only.

## Commands

- test: `flutter test`
- build the demo: `flutter build linux --release`
- test both versions on hidden X servers, 8 cases at once (about a minute): `scripts/verify_nested.sh [WORD of a case]`
- an app tests its own lock the same way with `package:gatelock_window/nested.dart` (`HiddenScreen`, `becomes`), in a `dart run` tool

## What the nested tests cover

Each case runs for the Python lock and for this one, and for each mix where two locks meet: a typed word, a click, SIGTERM, `kill -9`, an input that another program has, monitors that go and come, a stronger lock that comes late, a new keymap, a dead sync, an X server that dies or is not there.

On each hidden screen another window has the focus, as on a real desktop. Without it a lock that gets no keys passes: X then sends them to the window under the mouse (2027-01-02, diet-guard).

Five differences, on purpose:

- When the monitor with the focus goes, this lock moves the keys to the next one. In Python the user has to click on a field first.
- When another program has the input as the lock comes, the user of the Python one has to click on a field later. Here the typing works at once.
- A sync that never answers stops the Python window. Here the buttons still work.
- On a monitor above 1080p this lock draws bigger. Python draws the same pixels on each.
- A teardown that never ends keeps the Python lock on the screen. Here it has 10 s.

A real switch to a text console cannot be tested there. The tests check the keymap option that forbids it.

## A lock whose rules stay in Python

The window is then a program that Python starts: `gatelock.flutter_window.FlutterWindow` there, `Brain` here. They talk in lines of JSON: `{"state": {...}}` and `{"close": true}` come on stdin, `{"event": "..."}` goes out on stdout, and every other line on stdout is a log line. The end of stdin closes the window, so it never outlives its rules. The last event of an orderly end is `closed`; without it `FlutterWindow.wait` raises `WindowDiedError`, and the lock falls back to Tk.

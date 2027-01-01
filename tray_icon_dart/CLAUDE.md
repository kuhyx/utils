# tray_icon (Dart)

An icon in the tray of i3bar for a Dart program. It takes the place of `Gtk.StatusIcon` in Python. First user: the tray of leetcode-guard.

```dart
final icon = await TrayIcon.start('name', TrayLook(icon: 'user-busy', tooltip: 'text', menu: [TrayItem('quit', '✕')]));
icon.clicks.listen(...);   // left click
icon.picks.listen(...);    // id of a menu line
icon.show(nextLook);
await icon.close();
```

- GTK runs in its own isolate, as its loop blocks the thread. Only `g_idle_add` may be called from the other side.
- `GtkStatusIcon` on purpose: an AppIndicator opens only a menu on a left click.
- control-panel of digital-wellbeing needs submenus and a drawn SVG icon too: add them with its port.

## Commands

- test: `dart test` (cold about 10 s; a broken icon fails after 10 s per step, not after 60 s; real clicks on a real i3bar, on a hidden screen)

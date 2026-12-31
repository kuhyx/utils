import 'dart:async';
import 'dart:ui';

import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sickdays_picker/src/picker_window.dart';
import 'package:sickdays_picker/src/sick_day_writer.dart';

/// The program `sickdays-picker`: the window, which Escape closes.
class PickerApp extends StatelessWidget {
  /// The program on the pool of [writer].
  const PickerApp({required this.writer, this.onClose = _exit, super.key});

  /// The pool, and the only way to write to it.
  final SickDayWriter writer;

  /// What Escape does; by default the program ends.
  final VoidCallback onClose;

  /// Cancelable, so the window is asked first and can end its sync.
  static void _exit() => unawaited(
    ServicesBinding.instance.exitApplication(AppExitType.cancelable),
  );

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Sick days',
    debugShowCheckedModeBanner: false,
    theme: buildDarkTheme(),
    // Above the navigator, so that it works wherever the focus is.
    builder: (_, child) => CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): onClose},
      child: child!,
    ),
    home: PickerWindow(writer: writer),
  );
}

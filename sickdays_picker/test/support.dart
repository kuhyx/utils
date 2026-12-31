import 'dart:async';
import 'dart:io';

import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sickdays/sickdays.dart';
import 'package:sickdays_picker/sickdays_picker.dart';

/// A pool in a temporary folder, on 2026-10-20, a Tuesday.
class Home {
  Home() {
    addTearDown(() => folder.deleteSync(recursive: true));
  }

  final Directory folder = Directory.systemTemp.createTempSync('picker');

  /// What the pool and the picker warned about.
  final List<String> log = [];

  /// The free days; null when that pool is broken.
  Set<Day>? free = {};

  /// Holds each sync until it completes.
  Completer<void> network = Completer()..complete();

  late final SickDays days = SickDays(
    directory: folder,
    clock: () => DateTime(2026, 10, 20, 12),
    log: log.add,
    isFreeDay: (day) async =>
        free?.contains(day) ??
        (throw ConflictCheckUnavailableException('broken')),
  );
  late final SickDayWriter writer = SickDayWriter(
    days,
    sync: () => network.future,
  );

  /// The lines of the trail: one more after each write.
  int get writes {
    final trail = days.pool.file('audit.jsonl');
    return trail.existsSync() ? trail.readAsLinesSync().length : 0;
  }
}

/// Shows [child] as an app of kuhy's does.
Widget themed(Widget child) => MaterialApp(
  theme: buildDarkTheme(),
  home: Scaffold(body: child),
);

extension PoolTester on WidgetTester {
  /// Lets the files of the pool be read and written, then draws the result.
  ///
  /// A file needs real time, and each step after it a turn of the test's own
  /// clock; a write has many such steps.
  Future<void> settle() async {
    for (var step = 0; step < 60; step++) {
      await runAsync(() => Future<void>.delayed(_diskTime));
      await pump(_diskTime);
    }
  }

  /// Taps the widget with [key] and lets the pool do its work.
  Future<void> tapKey(String key) async {
    await ensureVisible(find.byKey(ValueKey(key)));
    await tap(find.byKey(ValueKey(key)));
    await settle();
  }
}

const _diskTime = Duration(milliseconds: 4);

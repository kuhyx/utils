/// Records what kuhy does inside one of his own apps, from the inside.
library;

import 'dart:async';

import 'package:app_recorder/src/recorder.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The start of it all. An app never calls this: Flutter's generated
/// registrant does, before `main()`.
abstract final class AppRecorder {
  static const _channel = MethodChannel('dev.kuhy.app_recorder');

  /// Waits for the app to start Flutter's bindings, and then for the switch.
  /// An isolate without a window never starts them, so the wait has an end.
  static void registerWith() {
    var left = 600;
    Timer.periodic(const Duration(milliseconds: 200), (timer) {
      if (ready()) {
        timer.cancel();
        Recorder(
          where: () => _channel.invokeMapMethod<String, Object?>('where'),
          picture: () => _channel.invokeMethod<Uint8List>('picture'),
        ).attach();
      } else if (--left == 0) {
        timer.cancel();
      }
    });
  }

  /// Whether the app has its bindings. To make them here would take the choice
  /// of their zone and class away from the app.
  @visibleForTesting
  static bool Function() ready = _ready;

  static bool _ready() {
    try {
      WidgetsBinding.instance;
      return true;
      // Flutter has no other way to ask: it throws an Error.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return false;
    }
  }
}

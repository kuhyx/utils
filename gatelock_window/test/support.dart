import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gatelock_window/gatelock_window.dart';

import '../../gatelock_dart/test/fake_screen.dart';

export '../../gatelock_dart/test/fake_screen.dart';

/// A timer that repeats when the test says so.
class Beat extends FakeTimer {
  new(this.pause, this._body);

  final Duration pause;
  final void Function(Timer) _body;

  void fire() {
    if (isActive) _body(this);
  }
}

/// A window over a [FakeScreen], in a runtime folder of its own.
class WindowBench {
  new({
    this.policy = const GrabPolicy(),
    this.rank = 100,
    FutureOr<void> Function()? onClose,
    TakeTurn? takeTurn,
    FakeScreen? over,
    Monitor? Function(List<Monitor> monitors)? stripOn,
  }) : screen = over ?? FakeScreen() {
    addTearDown(() => folder.deleteSync(recursive: true));
    window = GateWindow(
      screen: screen,
      arbiter: arbiter,
      vt: VtSwitch(
        run: (program, args) async {
          screen.asked.add([program, ...args].join(' '));
          return 'options:       srvrkeys:none\n';
        },
        devices: () => 'keyboard',
        warn: log.add,
      ),
      policy: policy,
      onClose: onClose,
      onShown: () => shown++,
      stripOn: stripOn,
      takeTurn: takeTurn ?? (_) async => null,
      repeat: (pause, body) {
        final beat = Beat(pause, body);
        beats.add(beat);
        return beat;
      },
      uptime: () => now,
    );
  }

  final Directory folder = Directory.systemTemp.createTempSync('gate');
  final GrabPolicy policy;
  final int rank;
  final FakeScreen screen;
  final log = <String>[];
  final beats = <Beat>[];
  Duration now = Duration.zero;
  int shown = 0;

  late final GateWindow window;
  late final Arbiter arbiter = claimant('gate', rank);

  /// Another lock in the same folder.
  Arbiter claimant(String app, int rank, {String grab = 'global'}) => Arbiter(
    app,
    rank,
    grab: grab,
    disableVt: true,
    runtimeDir: folder,
    warn: log.add,
  );

  /// The claims that are there.
  List<String> get claims => [for (final one in arbiter.live()) one.app];

  /// Fires the live timers with [pause] once.
  void tick(Duration pause) {
    now += pause;
    for (final beat in [...beats]) {
      if (beat.pause == pause) beat.fire();
    }
  }
}

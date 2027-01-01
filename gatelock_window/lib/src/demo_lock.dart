/// The stand-in lock of `gatelock-demo`, for the tests on a hidden screen.
library;

import 'dart:async';
import 'dart:io';

import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:gatelock/gatelock.dart';
import 'package:gatelock_window/src/corner_strip.dart';
import 'package:gatelock_window/src/gate_app.dart';
import 'package:gatelock_window/src/gate_run.dart';
import 'package:gatelock_window/src/gate_scroll.dart';
import 'package:gatelock_window/src/gate_window.dart';
import 'package:material_ui/material_ui.dart';

/// What the command line of the demo asks for.
class DemoOptions {
  /// Reads `APP RANK [--hard] [--credit FILE] [--stuck-close]`; throws a
  /// [FormatException] for anything else.
  factory parse(List<String> args) {
    final rest = [...args];
    final hard = rest.remove('--hard');
    final stuck = rest.remove('--stuck-close');
    final at = rest.indexOf('--credit');
    String? credit;
    if (at >= 0 && at + 1 < rest.length) {
      credit = rest[at + 1];
      rest.removeRange(at, at + 2);
    }
    if (rest.length != 2) throw const FormatException('not APP RANK');
    return DemoOptions._(rest[0], int.parse(rest[1]), hard, stuck, credit);
  }

  const new _(this.app, this.rank, this.hard, this.stuckClose, this.credit);

  /// The name in the claim.
  final String app;

  /// The rank in the claim.
  final int rank;

  /// Whether it takes the input and the consoles.
  final bool hard;

  /// Whether the app's teardown never ends, as with a sync that is dead.
  final bool stuckClose;

  /// A file to watch: `yes` in it lifts the lock, `hang` never answers and
  /// anything else is an error.
  final String? credit;
}

/// A lock with one field and one button. A word and Enter in the field:
/// `open` ends it, `study` frees the screen for some seconds with the strip on
/// it, and `boom` throws.
class DemoLock {
  /// Says on [say] what happens, one line each.
  new(
    this.options, {
    required this.screen,
    required this.say,
    required this.arbiter,
    this.vt,
    this.study = const Duration(seconds: 3),
  });

  /// The command line.
  final DemoOptions options;

  /// The X server.
  final XScreen screen;

  /// Gets the lines: `ARMED`, `GRAB 0|1`, `BTN x y`, `TEXT ...`, `CLICKED`,
  /// `STRIP`.
  final void Function(String line) say;

  /// The claim.
  final Arbiter arbiter;

  /// The consoles.
  final VtSwitch? vt;

  /// How long the word `study` frees the screen.
  final Duration study;

  final _text = TextEditingController();
  final GlobalKey _button = GlobalKey();

  /// The window.
  late final GateWindow window = GateWindow(
    screen: screen,
    arbiter: arbiter,
    vt: vt,
    policy: policyOf(options),
    onShown: () => say('ARMED'),
    onClose: options.stuckClose ? () => Completer<void>().future : null,
  );

  /// What a lock with [options] takes.
  static GrabPolicy policyOf(DemoOptions options) =>
      GrabPolicy(mode: options.hard ? LockMode.hard : LockMode.soft);

  /// Shows the lock until it is over.
  Future<int> run(GateRun run) async {
    run.show(window, app);
    await window.open();
    final credit = options.credit;
    final watch = credit == null
        ? null
        : watchCredit(
            [credit],
            isDone: () => _credited(credit),
            onCredit: window.close,
          );
    final reports = Timer.periodic(
      const Duration(milliseconds: 250),
      (_) => _report(),
    );
    await window.closed;
    reports.cancel();
    watch?.cancel();
    return 0;
  }

  static Future<bool> _credited(String path) async {
    final file = File(path);
    if (!file.existsSync()) return false;
    return switch (file.readAsStringSync().trim()) {
      'yes' => true,
      'hang' => await Completer<bool>().future,
      final other => throw FormatException('the sync is dead', other),
    };
  }

  void _report() {
    say('GRAB ${window.guard.held ? 1 : 0}');
    final box = _button.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final ratio = MediaQuery.devicePixelRatioOf(_button.currentContext!);
    final at = box.localToGlobal(box.size.center(Offset.zero)) * ratio;
    say('BTN ${at.dx.round()} ${at.dy.round()}');
  }

  void _clicked() {
    say('CLICKED');
    unawaited(window.close());
  }

  Future<void> _entered(String word) async {
    say('TEXT $word');
    _text.clear();
    switch (word) {
      case 'open':
        await window.close();
      case 'study':
        await _study();
      case 'boom':
        throw StateError('boom');
    }
  }

  Future<void> _study() async {
    if (!await window.suspend()) return;
    say('STRIP');
    final left = Stopwatch()..start();
    window.showStrip(() {
      final rest = study - left.elapsed;
      if (rest <= Duration.zero) return null;
      return StripContent(options.app, ['${rest.inSeconds} s']);
    }, onEnd: () => unawaited(window.resume()));
  }

  /// What it draws.
  late final Widget app = GateApp(window: window, surface: _surface);

  Widget _surface(BuildContext context, GateSurface at) {
    final theme = at.theme;
    return GateScroll(
      name: at.monitor.name,
      center: true,
      child: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: theme.md,
          children: [
            Text(options.app, style: theme.title(AppPalette.textOnDark)),
            ListenableBuilder(
              listenable: window,
              builder: (context, _) => Icon(
                window.failed ? Icons.warning_amber : Icons.lock_outline,
                // wcag-ok: a lock is dark in both themes.
                color: window.failed ? AppPalette.warning : AppPalette.accent,
              ),
            ),
            TextField(
              controller: _text,
              autofocus: at.first,
              // Else a word that is entered takes the keys from the field.
              onEditingComplete: () {},
              onSubmitted: _entered,
              inputFormatters: [LengthLimitingTextInputFormatter(40)],
            ),
            FilledButton(
              key: at.first ? _button : null,
              onPressed: _clicked,
              child: Text(options.app),
            ),
          ],
        ),
      ),
    );
  }
}

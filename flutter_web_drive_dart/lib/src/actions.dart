import 'dart:convert';
import 'dart:io';

import 'package:chromium/chromium.dart';
import 'package:flutter_web_drive/src/errors.dart';
import 'package:flutter_web_drive/src/keys.dart';
import 'package:flutter_web_drive/src/page.dart';
import 'package:flutter_web_drive/src/page_js.dart';
import 'package:flutter_web_drive/src/semantics.dart';
import 'package:python_compat/python_compat.dart';

/// How long to wait between two looks at the page.
const Duration pollEvery = Duration(milliseconds: 250);

/// [seconds] as a time.
Duration secondsLong(double seconds) =>
    Duration(microseconds: (seconds * 1e6).round());

/// What each verb does on the page.
extension Actions on DrivenPage {
  Future<List<SemanticsNode>> _look() async {
    await evaluate(enableJs);
    return parseNodes(await evaluate(collectJs));
  }

  /// The nodes, once there are any.
  Future<List<SemanticsNode>> nodes({double timeout = 5}) async {
    final clock = Stopwatch()..start();
    while (true) {
      final nodes = await _look();
      if (nodes.isNotEmpty) return nodes;
      if (clock.elapsed >= secondsLong(timeout)) {
        throw DriveError(
          'semantics',
          'no Flutter semantics nodes after ${pythonGeneral(timeout)}s '
              '(not a Flutter page, or still loading?)',
        );
      }
      await Future<void>.delayed(pollEvery);
    }
  }

  /// Width and height of the viewport in CSS pixels, as screenshots use them.
  Future<(int, int)> viewport() async {
    final size = await evaluate(viewportJs);
    if (size case [final num width, final num height]) {
      return (width.toInt(), height.toInt());
    }
    throw DriveError('viewport', 'the page gave no size: $size');
  }

  /// A real left click: move, press, release, as Flutter wants to see it.
  Future<void> _click(double x, double y) async {
    await call('Input.dispatchMouseEvent', {
      'type': 'mouseMoved',
      'x': x,
      'y': y,
    });
    for (final type in const ['mousePressed', 'mouseReleased']) {
      await call('Input.dispatchMouseEvent', {
        'type': type,
        'x': x,
        'y': y,
        'button': 'left',
        'clickCount': 1,
      });
    }
  }

  /// Clicks the middle of the best node that [target] names.
  Future<String> tap(String target, {bool contains = false}) async {
    final all = await nodes();
    final hits = findNodes(all, target, contains: contains);
    if (hits.isEmpty) {
      throw DriveError(
        'tap',
        'no node labelled "$target"; tappable: ${tappableHint(all)}',
      );
    }
    final best = hits.first;
    final (x, y) = best.center;
    final (width, height) = await viewport();
    if (x < 0 || x >= width || y < 0 || y >= height) {
      throw DriveError(
        'tap',
        '"${best.oneLine}" is off-screen at '
            '(${pythonGeneral(x)}, ${pythonGeneral(y)}); scroll first',
      );
    }
    await _click(x, y);
    final more = hits.length > 1
        ? ' (${hits.length} matches; took the first)'
        : '';
    return 'tapped $best$more';
  }

  /// Clicks at a point of the viewport.
  Future<String> tapAt(double x, double y) async {
    await _click(x, y);
    return 'tapped (${pythonGeneral(x)}, ${pythonGeneral(y)})';
  }

  /// Types into the focused field. It never says what it typed.
  Future<String> insertText(String text) async {
    if (!pythonTruthOf(await evaluate(focusJs))) {
      throw const DriveError(
        'text',
        'no focused text field; tap the field first',
      );
    }
    await call('Input.insertText', {'text': text});
    return 'inserted ${text.runes.length} characters';
  }

  /// Presses and releases the key [name].
  Future<String> pressKey(String name) async {
    final key = keys[name];
    if (key == null) {
      throw DriveError(
        'key',
        'unknown key ${pythonReprOf(name)}; known: ${keys.keys.join(', ')}',
        exitUsage,
      );
    }
    final which = {
      'key': key.key,
      'code': key.code,
      'windowsVirtualKeyCode': key.virtual,
    };
    await call('Input.dispatchKeyEvent', {
      'type': 'keyDown',
      ...which,
      if (key.text.isNotEmpty) 'text': key.text,
    });
    await call('Input.dispatchKeyEvent', {'type': 'keyUp', ...which});
    return 'pressed $name';
  }

  /// Turns the mouse wheel at a point, or in the middle of the viewport.
  Future<String> scroll(double dx, double dy, {(double, double)? at}) async {
    final (double x, double y) =
        at ??
        switch (await viewport()) {
          (final width, final height) => (width / 2, height / 2),
        };
    await call('Input.dispatchMouseEvent', {
      'type': 'mouseWheel',
      'x': x,
      'y': y,
      'deltaX': dx,
      'deltaY': dy,
    });
    return 'scrolled (${pythonGeneral(dx)}, ${pythonGeneral(dy)}) '
        'at (${pythonGeneral(x)}, ${pythonGeneral(y)})';
  }

  /// Waits until a node that [target] names, with [flag], is there; or is not,
  /// with [gone]. After [timeout] it fails with the picture that [snap] made.
  Future<String> waitFor(
    String target, {
    required double timeout,
    required Future<String> Function() snap,
    bool contains = false,
    bool gone = false,
    String? flag,
    String? row,
  }) async {
    final scoped = (row ?? '').isNotEmpty;
    final what =
        '"$target"${scoped ? ' in row "$row"' : ''}'
        '${(flag ?? '').isEmpty ? '' : ' [$flag]'}';
    final clock = Stopwatch()..start();
    while (true) {
      final all = await _look();
      final hit = findNodes(
        scoped ? nodesInRow(all, row!) : all,
        target,
        contains: contains,
      ).where((node) => flag == null || node.flags.contains(flag)).firstOrNull;
      if (hit != null && !gone) return 'found $hit';
      if (hit == null && gone) return 'gone: $what';
      if (clock.elapsed >= secondsLong(timeout)) {
        throw DriveError(
          'wait',
          '$what ${gone ? 'still present' : 'not present'} after '
              '${pythonGeneral(timeout)}s; screenshot ${await snap()}',
        );
      }
      await Future<void>.delayed(pollEvery);
    }
  }

  /// Writes a PNG of the viewport to [out]; fails when it has fewer than
  /// [minColours] colours, so it looks blank.
  Future<String> screenshot(PythonPath out, {int minColours = 0}) async {
    final answer = await call('Page.captureScreenshot', {'format': 'png'});
    final data = '${answer['data']}';
    try {
      File(out.text)
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(base64Decode(data));
    } on FileSystemException catch (error) {
      throw DriveError(
        'shot',
        'cannot write $out: ${error.osError?.message ?? error.message}',
      );
    }
    final stats = await evaluate('$imageStatsFn(${jsonEncode(data)})');
    if (stats case {
      'w': final num width,
      'h': final num height,
      'colours': final num colours,
      'stddev': final num deviation,
    }) {
      final summary =
          '$out ${width.toInt()}x${height.toInt()} '
          'colours=${colours.toInt()} '
          'stddev=${pythonFixed(deviation.toDouble(), 1)}';
      if (colours >= minColours) return summary;
      throw DriveError(
        'shot',
        'screenshot looks blank '
            '(${colours.toInt()} colours < $minColours): $summary',
      );
    }
    throw DriveError('shot', 'the page cannot read its picture: $stats');
  }

  /// Errors, and warnings if [warnings], since the page was loaded: Chromium
  /// tells them again to who asks. The second value counts the errors.
  Future<(String, int)> console({int limit = 20, bool warnings = false}) async {
    final lines = [
      for (final event in await eventsOf(const ['Runtime', 'Log']))
        ?_line(event),
    ];
    final shown = [
      for (final (level, text) in lines)
        if (warnings || level == 'error') '$level: $text',
    ];
    final from = limit > 0 && shown.length > limit ? shown.length - limit : 0;
    return (
      shown.isEmpty ? 'no console errors' : shown.sublist(from).join('\n'),
      lines.where((line) => line.$1 == 'error').length,
    );
  }
}

/// How bad an event is and what it says; null when it is not worth telling.
(String, String)? _line(CdpEvent event) {
  final params = event.params;
  switch (event.method) {
    case 'Runtime.consoleAPICalled':
      final type = params['type'];
      if (type != 'error' && type != 'assert' && type != 'warning') return null;
      final words = [
        for (final argument in params['args'] as List? ?? const [])
          if (argument is Map)
            if (argument.containsKey('value'))
              pythonStrOf(argument['value'])
            else
              '${argument['description'] ?? ''}',
      ];
      return (type == 'warning' ? 'warning' : 'error', words.join(' '));
    case 'Runtime.exceptionThrown':
      final details = params['exceptionDetails'] as Map? ?? const {};
      final exception = details['exception'] as Map? ?? const {};
      final first = '${exception['description'] ?? ''}'.split('\n').first;
      final text = '${details['text'] ?? 'exception'} $first';
      return ('error', pythonStrip(text));
    case 'Log.entryAdded':
      final entry = params['entry'] as Map? ?? const {};
      final level = entry['level'];
      if (level != 'error' && level != 'warning') return null;
      return ('$level', '${entry['text'] ?? ''}');
  }
  return null;
}

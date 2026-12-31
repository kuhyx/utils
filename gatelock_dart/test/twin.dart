import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

/// The Python twin in a process of its own.
class Twin {
  new _(this._process)
    : _errors = _process.stderr.transform(utf8.decoder).join(),
      _answers = StreamIterator(
        _process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      );

  /// Starts it; the test ends it.
  static Future<Twin> start() async {
    final driver = File('test/twin_driver.py').absolute;
    final root = driver.parent.parent.parent.path;
    final twin = Twin._(
      await Process.start(
        'python3',
        [driver.path],
        environment: {
          'PYTHONPATH': [
            for (final name in [
              'gatelock',
              'earned_time',
              'freedays',
              'sickdays',
            ])
              '$root/$name',
          ].join(':'),
        },
      ),
    );
    addTearDown(twin.kill);
    return twin;
  }

  final Process _process;
  final Future<String> _errors;
  final StreamIterator<String> _answers;

  /// Ends it as a crash would.
  Future<void> kill() async {
    _process.kill(ProcessSignal.sigkill);
    await _process.exitCode;
  }

  /// The answer to one call.
  Future<Object?> call(
    String name, [
    Map<String, Object?> ask = const {},
  ]) async {
    _process.stdin.writeln(jsonEncode({'call': name, ...ask}));
    if (!await _answers.moveNext()) fail(await _errors);
    return jsonDecode(_answers.current);
  }
}

/// A new folder that the test deletes.
Directory tempFolder() {
  final dir = Directory.systemTemp.createTempSync('gatelock_test');
  addTearDown(() => dir.deleteSync(recursive: true));
  return dir;
}

/// Takes a warning and does nothing.
void ignore(String _) {}

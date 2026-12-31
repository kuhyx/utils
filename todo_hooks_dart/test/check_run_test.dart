@TestOn('linux')
library;

import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';
import 'package:todo_hooks/src/check_run.dart';
import 'package:todo_hooks/src/context.dart';

void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('check_run'));
  tearDown(() => folder.deleteSync(recursive: true));

  Future<CheckResult> check(String text, {Map<String, String>? environment}) =>
      runCheck(
        Context(
          environment ?? Platform.environment,
          folder: folder.path,
          out: print,
          input: const Stream.empty(),
        ),
        text,
        PythonPath(folder.path),
        limit: const Duration(seconds: 1),
      );

  test('a slow check ends with all that it has started', () async {
    final clock = Stopwatch()..start();
    final result = await check(r'sleep 30 & echo $! >child; wait');
    expect(result.passed, isFalse);
    expect(result.words, 'timed out after 1s');
    expect(clock.elapsed, lessThan(const Duration(seconds: 10)));
    final child = File('${folder.path}/child').readAsStringSync().trim();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final status = File('/proc/$child/stat');
    // Gone, or dead and not yet collected.
    expect(
      status.existsSync() ? status.readAsStringSync() : ') Z ',
      contains(') Z '),
    );
  });

  test('a check that cannot start is no crash', () async {
    final result = await check('true', environment: {'PATH': '/nowhere'});
    expect(result.passed, isFalse);
  });

  test('the check does not see what git told the hook', () async {
    final result = await check(
      r'test -z "$GIT_DIR"',
      environment: {...Platform.environment, 'GIT_DIR': '/x'},
    );
    expect(result.passed, isTrue);
  });
}

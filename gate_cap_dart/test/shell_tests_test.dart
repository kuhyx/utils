/// The shell tests of fit.sh, with each twin. Most of their time they sleep,
/// so they have a suite of their own, next to `twin_test.dart`.
@TestOn('linux')
@Timeout(Duration(minutes: 10))
library;

import 'dart:io';

import 'package:test/test.dart';

void main() {
  test('the shell tests of fit.sh pass both ways', () async {
    await Future.wait([
      for (final way in ['python', 'dart'])
        () async {
          final done = await Process.run(
            '../gate_cap/tests/test_fit.sh',
            [],
            environment: {'UTILS_GATE': way},
          );
          expect(done.exitCode, 0, reason: '$way: ${done.stdout}');
        }(),
    ]);
  });
}

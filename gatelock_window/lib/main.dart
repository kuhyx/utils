/// `gatelock-demo`: a lock with one field, for the tests on a hidden screen.
library;

import 'dart:io';

import 'package:gatelock_window/gatelock_window.dart';
import 'package:gatelock_window/src/demo_lock.dart';

void main(List<String> args) {
  // Without a folder of its own it would queue among the real locks, and
  // could lock the screen of whoever tries it.
  final folder = Platform.environment['GATELOCK_RUNTIME_DIR'] ?? '';
  if (folder.isEmpty) {
    stderr.writeln('gatelock-demo: set GATELOCK_RUNTIME_DIR to a test folder');
    exit(2);
  }
  final DemoOptions options;
  try {
    options = DemoOptions.parse(args);
  } on FormatException catch (error) {
    stderr.writeln('gatelock-demo: $error');
    exit(2);
  }
  final policy = DemoLock.policyOf(options);
  final errors = ErrorReporter(
    app: 'gatelock-demo',
    repo: 'utils',
    // The tests break it on purpose: nothing of that is a real error.
    spool: '$folder/errors',
  );
  runLock(
    errors,
    (run) => DemoLock(
      options,
      screen: GtkXScreen(),
      say: stdout.writeln,
      arbiter: Arbiter(
        options.app,
        options.rank,
        grab: policy.kind.name,
        disableVt: policy.disableVt,
      ),
    ).run(run),
  );
}

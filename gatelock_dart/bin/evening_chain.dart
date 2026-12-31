import 'dart:io';

import 'package:gatelock/gatelock.dart';

/// Shows the unpaid gates of this evening, or says which they are.
Future<void> main(List<String> args) async {
  exitCode = await eveningChainMain(
    args,
    open: () => switch (Platform.environment['HOME']) {
      final home? when home.isNotEmpty => EveningChain.production(
        Directory(home),
      ),
      _ => throw StateError('HOME is not set'),
    },
    say: stdout.writeln,
    complain: stderr.writeln,
  );
  await stdout.flush();
}

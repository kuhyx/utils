import 'dart:async';
import 'dart:io';

import 'package:gatelock/gatelock.dart';

/// Makes the lock that holds the input step back for a Claude agent's test.
Future<void> main(List<String> args) async {
  final stop = Completer<void>();
  void end(ProcessSignal _) {
    if (!stop.isCompleted) stop.complete();
  }

  final signals = [
    ProcessSignal.sigterm.watch().listen(end),
    ProcessSignal.sigint.watch().listen(end),
  ];
  exitCode = await agentReleaseMain(
    args,
    say: stdout.writeln,
    complain: stderr.writeln,
    stop: stop.future,
  );
  for (final signal in signals) {
    await signal.cancel();
  }
  await stdout.flush();
}

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:game_recording/src/config.dart';
import 'package:game_recording/src/encoder.dart';
import 'package:game_recording/src/finalize.dart';
import 'package:game_recording/src/options.dart';
import 'package:game_recording/src/policy.dart';
import 'package:game_recording/src/procs.dart';
import 'package:game_recording/src/recorder.dart';
import 'package:game_recording/src/timeline.dart';
import 'package:python_compat/python_compat.dart';

const String _sessionArgument = '--session-id=';
const String _feedbackArgument = '--feedback-dir=';

/// How often the recorder is looked at.
const Duration _poll = Duration(milliseconds: 500);

/// [command] with `<prefix><value>` for the game, after `--`; one that is there
/// wins.
List<String> withArgument(List<String> command, String prefix, String value) =>
    argumentValue(command, prefix).isNotEmpty
    ? command
    : [...command, if (!command.contains('--')) '--', '$prefix$value'];

/// The folder of the telemetry: what the game is told, else `feedback/` in the
/// folder of its binaries.
String feedbackFolder(
  List<String> command,
  Map<String, String> environment,
  Config config,
) {
  final told = argumentValue(command, _feedbackArgument);
  if (told.isNotEmpty) return PythonPath(told).text;
  final binaries = environment[config.binariesVariable] ?? '';
  final folder = binaries.isNotEmpty
      ? PythonPath(binaries)
      : PythonPath(environment['HOME'] ?? '') / config.binariesDir;
  return (folder / 'feedback').text;
}

/// A new id: the unix time and four hex digits.
String _newSession() {
  final digits = Random.secure().nextInt(0x10000).toRadixString(16);
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  return '$now-run-${digits.padLeft(4, '0')}';
}

/// Runs [body] while the signals for us go to [game], so that we live until the
/// recording is done. Ctrl-C reaches the game on its own.
Future<T> _passingSignals<T>(Child game, Future<T> Function() body) async {
  final signals = [
    ProcessSignal.sigint.watch().listen((_) {}),
    for (final signal in [ProcessSignal.sigterm, ProcessSignal.sighup])
      signal.watch().listen(game.send),
  ];
  try {
    return await body();
  } finally {
    for (final signal in signals) {
      await signal.cancel();
    }
  }
}

/// Looks at the recorder until the game ends.
Future<void> _watch(Child game, Recorder recorder, double maxSeconds) async {
  Timer? end;
  while (game.running) {
    final records = await recorder.step();
    if (maxSeconds > 0 && (records || recorder.off)) {
      end ??= Timer(
        Duration(microseconds: (maxSeconds * 1000000).round()),
        () => game.send(ProcessSignal.sigterm),
      );
    }
    await game.endsWithin(_poll);
  }
  end?.cancel();
}

Future<void> _finish(
  RecordingPaths paths,
  Config config,
  void Function(String line) say,
) async {
  if (!File(paths.meta).existsSync()) return;
  try {
    final document = await finalize(paths.meta, config.moments);
    final video = document['video']! as Map<String, Object?>;
    final events = document['events']! as List<Moment>;
    final parts = (video['parts']! as List).length;
    say(
      '${paths.folder}/${video['file']} '
      '(${pythonFixed(video['duration_s']! as double, 0)} s, '
      '${events.where(inRecording).length} moments'
      '${parts > 1 ? ', $parts parts' : ''})',
    );
    // The rules of a game run in there, and nothing may cost it its exit code.
  } on Object catch (error) {
    say('could not build the timeline: ${reasonOf(error)}');
  }
}

Future<int> _record(
  Child game,
  RecordingPaths paths,
  Config config,
  RunOptions options, {
  required Map<String, String> environment,
  required Future<Set<String>> usable,
  required void Function(String line) say,
}) async {
  final recorder = Recorder(
    game,
    paths,
    options: options,
    config: config,
    usable: await usable,
    environment: environment,
    say: say,
  );
  await _watch(game, recorder, options.maxSeconds);
  await recorder.stop();
  await _finish(paths, config, say);
  return await game.exited;
}

/// Runs the game in [command] and records it when it is the dev play of a
/// person. Returns the exit code of the game; trouble with the recording never
/// changes it.
///
/// Throws a [ProcessException] when the game does not start.
Future<int> superviseGame(
  List<String> command,
  Config config, {
  required Map<String, String> environment,
  required void Function(String line) say,
  RunOptions options = const RunOptions(),
}) async {
  final (:record, :reason) = decide(
    command,
    environment,
    config,
    force: options.force,
  );
  if (!record) {
    say('off ($reason)');
    final game = await Child.game(command, environment);
    return await _passingSignals(game, () => game.exited);
  }
  final session = [
    argumentValue(command, _sessionArgument),
    options.session,
    _newSession(),
  ].firstWhere((session) => session.isNotEmpty);
  final feedback = feedbackFolder(command, environment, config);
  // The graphics card takes a while to answer, so the game starts beside it.
  final usable = usableEncoders();
  final game = await Child.game(
    withArgument(
      withArgument(command, _sessionArgument, session),
      _feedbackArgument,
      feedback,
    ),
    environment,
  );
  return await _passingSignals(
    game,
    () => _record(
      game,
      RecordingPaths(feedback, session),
      config,
      options,
      environment: environment,
      usable: usable,
      say: say,
    ),
  );
}

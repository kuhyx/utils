import 'package:game_recording/src/config.dart';

/// Whether to record, and why or why not.
typedef Decision = ({bool record, String reason});

/// Two words of the engine that make a run headless or mute.
const List<(String, String)> _engineBlockers = [
  ('--display-driver', 'headless'),
  ('--audio-driver', 'Dummy'),
];

/// The value of the first argument that starts with [prefix], or nothing.
String argumentValue(List<String> arguments, String prefix) =>
    arguments
        .where((argument) => argument.startsWith(prefix))
        .firstOrNull
        ?.substring(prefix.length) ??
    '';

/// Why the arguments of the engine, those before `--`, mean that nobody sees
/// or hears this run.
String _engineBlocker(List<String> arguments) {
  final engine = arguments.takeWhile((argument) => argument != '--').toList();
  if (engine.contains('--headless')) return '--headless';
  for (final (flag, value) in _engineBlockers) {
    final at = engine.indexOf(flag);
    if (at >= 0 && engine.elementAtOrNull(at + 1) == value) {
      return '$flag $value';
    }
  }
  return '';
}

/// Why the environment says no. A flag counts only as `1`; a feedback folder
/// is a path, so any value counts.
String _environmentBlocker(Map<String, String> environment, Config config) {
  for (final name in config.blockingFlags) {
    if (environment[name] == '1') return '$name=1';
  }
  final path = config.envName('FEEDBACK_DIR');
  return (environment[path] ?? '').isEmpty ? '' : '$path is set';
}

/// Why the arguments of the game say that this is not dev play.
String _argumentBlocker(List<String> arguments, Config config) {
  if (arguments.contains('--no-dev') || !arguments.contains('--dev')) {
    return 'not a --dev run';
  }
  for (final marker in config.botArgs) {
    for (final argument in arguments) {
      if (argument.startsWith(marker)) return 'bot or test run ($argument)';
    }
  }
  final blocker = _engineBlocker(arguments);
  return blocker.isEmpty ? '' : 'headless or muted run ($blocker)';
}

/// Records only a dev run in a window on a real display; [force] is for tests.
Decision decide(
  List<String> arguments,
  Map<String, String> environment,
  Config config, {
  bool force = false,
}) {
  if ((environment['DISPLAY'] ?? '').isEmpty) {
    return (record: false, reason: 'no DISPLAY');
  }
  if (force) return (record: true, reason: 'forced');
  var reason = _environmentBlocker(environment, config);
  if (reason.isEmpty) reason = _argumentBlocker(arguments, config);
  return reason.isEmpty
      ? (record: true, reason: 'dev play')
      : (record: false, reason: reason);
}

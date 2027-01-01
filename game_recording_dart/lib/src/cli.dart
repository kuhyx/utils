import 'dart:io';

import 'package:game_recording/src/config.dart';
import 'package:game_recording/src/finalize.dart';
import 'package:game_recording/src/library.dart';
import 'package:game_recording/src/options.dart';
import 'package:game_recording/src/procs.dart';
import 'package:game_recording/src/supervise.dart';
import 'package:python_compat/arguments.dart';
import 'package:python_compat/python_compat.dart';

const String _usage = '''
usage: wrap [--session ID] [--force] [--audio SRC] [--fps N] [--max-seconds S]
            -- <game command>
       finalize <session>.rec.json
       latest | list [--dir D] [--session ID]
       open [N] [--dir D] [--session ID] [--dry-run]
''';

const String _help =
    '''
$_usage
wrap      run the game and record it when it is dev play of a person
finalize  make events.json and the chapters again
latest    the moments of the newest recording
list      all recordings, the newest first
open      play the newest recording in mpv, 3 seconds before moment N

  --session ID     the id for wrap, or the start of an id
  --force          record the run of a bot or a test too (tests only)
  --audio SRC      default, lavfi (silence) or a source of pulse
  --fps N          frames in a second, $defaultFps by default
  --max-seconds S  stop the game so long after the recording began (tests only)
  --dir D          the folder with the recordings
  --dry-run        print the command, do not play
''';

const Map<String, Option> _where = {'--dir': Option(), '--session': Option()};

const Map<String, Arguments> _commands = {
  'wrap': Arguments(
    options: {
      '--session': Option(),
      '--force': Option.flag(),
      '--audio': Option(),
      '--fps': Option(kind: Kind.integer),
      '--max-seconds': Option(kind: Kind.number),
    },
  ),
  'finalize': Arguments(
    places: [(name: 'meta', kind: Kind.text, optional: false)],
  ),
  'latest': Arguments(options: _where),
  'list': Arguments(options: _where),
  'open': Arguments(
    options: {..._where, '--dry-run': Option.flag()},
    places: [(name: 'n', kind: Kind.integer, optional: true)],
  ),
};

typedef _Call = ({String verb, Map<String, Object> values, List<String> game});

_Call _read(List<String> arguments) {
  if (arguments.firstOrNull case '-h' || '--help') throw const HelpAsked();
  final verb = arguments.firstOrNull;
  if (verb == null) {
    throw const UsageError('the following arguments are required: cmd');
  }
  final reader = _commands[verb];
  if (reader == null) {
    throw UsageError(
      'argument cmd: invalid choice: ${pythonReprOf(verb)} '
      '(choose from ${_commands.keys.join(', ')})',
    );
  }
  final wraps = verb == 'wrap';
  final (:values, rest: game, :unknown) = reader.read(
    arguments.sublist(1),
    stopAtPlace: wraps,
  );
  if (unknown.isNotEmpty) {
    throw UsageError('unrecognized arguments: ${unknown.join(' ')}');
  }
  if (wraps && game.isEmpty) {
    throw const UsageError(
      'the following arguments are required: game command',
    );
  }
  if (values['--fps'] case final int fps when fps < 1) {
    throw const UsageError('argument --fps: must be 1 or more');
  }
  return (verb: verb, values: values, game: game);
}

Future<int> _run(
  _Call call,
  Config config,
  Map<String, String> environment,
  StringSink out,
  StringSink err,
) async {
  final (:verb, :values, :game) = call;
  String text(String name) => values[name] as String? ?? '';
  if (verb == 'wrap') {
    return await superviseGame(
      game,
      config,
      environment: environment,
      say: (line) => err.writeln('record: $line'),
      options: RunOptions(
        force: values.containsKey('--force'),
        session: text('--session'),
        audio: values['--audio'] as String? ?? 'default',
        fps: values['--fps'] as int? ?? defaultFps,
        maxSeconds: values['--max-seconds'] as double? ?? 0,
      ),
    );
  }
  if (verb == 'finalize') {
    await finalize(text('meta'), config.moments);
    return 0;
  }
  final own = PythonPath(feedbackFolder(const [], environment, config));
  final folder = text('--dir').isEmpty
      ? (own / 'recordings').text
      : PythonPath(text('--dir')).text;
  if (verb == 'list') {
    out.writeln(listing(folder));
    return 0;
  }
  final document = newest(folder, text('--session'));
  if (verb == 'latest') {
    out.writeln(table(document));
    return 0;
  }
  final command = openCommand(document, folder, values['n'] as int?);
  if (values.containsKey('--dry-run')) {
    out.writeln(shellLine(command));
    return 0;
  }
  final player = await Process.start(
    command.first,
    command.sublist(1),
    mode: ProcessStartMode.inheritStdio,
  );
  return await player.exitCode;
}

/// Runs one command for the game that [config] describes and returns the exit
/// code: that of the game for `wrap`, 1 for a failure, 2 for bad arguments.
///
/// The entry program of a game is one line:
/// `exit(await runGameRecording(arguments, config));`. Below zero the code is
/// the signal that ended the game; `exit` makes 241 of -15, as Python does.
Future<int> runGameRecording(
  List<String> arguments,
  Config config, {
  StringSink? out,
  StringSink? err,
  Map<String, String>? environment,
}) async {
  final words = out ?? stdout;
  final errors = err ?? stderr;
  final around = environment ?? Platform.environment;
  try {
    return await _run(_read(arguments), config, around, words, errors);
  } on HelpAsked {
    words.write(_help);
    return 0;
  } on UsageError catch (error) {
    errors
      ..write(_usage)
      ..writeln('error: ${error.message}');
    return 2;
  } on NotThere catch (error) {
    errors.writeln(error.message);
  } on FormatException catch (error) {
    errors.writeln('error: broken recording: ${error.message}');
  } on ProgramError catch (error) {
    errors.writeln('error: $error');
  } on IOException catch (error) {
    errors.writeln('error: $error');
  }
  return 1;
}

import 'dart:io';

import 'package:args/args.dart';
import 'package:focus_project/focus_project.dart';

/// Opens the focus screen of the tutor and the site of the active project.
Future<void> main(List<String> arguments) async {
  final parser = ArgParser()
    ..addFlag('help', abbr: 'h', negatable: false, help: 'show this text')
    ..addFlag('no-site', negatable: false, help: 'only the tutor focus screen');
  final ArgResults options;
  try {
    options = parser.parse(arguments);
    if (options.rest.isNotEmpty) {
      throw FormatException('unrecognized: ${options.rest.join(' ')}');
    }
  } on FormatException catch (error) {
    stderr.writeln('open: ${error.message}\n${parser.usage}');
    exitCode = 2;
    return;
  }
  if (options.flag('help')) {
    stdout.writeln('usage: open [--no-site]\n${parser.usage}');
    return;
  }
  final tutor = Platform.environment['FOCUS_TUTOR_RUN'] ?? '';
  final opened =
      await FocusProjects(
        log: (message) => stderr.writeln('focus_project.open: $message'),
      ).openWork(
        tutor: FocusProjects.expandHome(
          tutor.isEmpty ? '~/src/tutor/run.sh' : tutor,
        ),
        withSite: !options.flag('no-site'),
      );
  exitCode = opened ? 0 : 1;
}

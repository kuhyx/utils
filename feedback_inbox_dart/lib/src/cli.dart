import 'dart:io';

import 'package:args/args.dart';
import 'package:feedback_inbox/src/inbox.dart';
import 'package:feedback_inbox/src/paths.dart';
import 'package:feedback_inbox/src/todo.dart';
import 'package:feedback_inbox/src/units.dart';
import 'package:kuhy_credit_dart/kuhy_credit_dart.dart';
import 'package:python_compat/lock.dart';

final ArgParser _parser = ArgParser()
  ..addFlag('help', abbr: 'h', negatable: false)
  ..addCommand('run', ArgParser()..addOption('wait', defaultsTo: '15'))
  ..addCommand('sync');

String get _usage => '''
usage: feedback-inbox run [--wait SECONDS]
       feedback-inbox sync

run   import the new bundles as tasks; wait up to 15 s for half-written ones
sync  watch the folders of the games that are there now

${creditLine()}''';

/// Runs the command in [arguments] and returns the exit code.
Future<int> runInbox(
  List<String> arguments, {
  Paths? paths,
  Todo? todo,
  Systemctl systemctl = runSystemctl,
  StringSink? out,
  StringSink? err,
}) async {
  final say = err ?? stderr;
  final places = paths ?? Paths.ofUser();
  try {
    final options = _parser.parse(arguments);
    if (options.flag('help')) {
      (out ?? stdout).writeln(_usage);
      return 0;
    }
    switch (options.command) {
      case ArgResults(name: 'run', rest: []) && final run:
        final wait = double.tryParse(run.option('wait')!);
        if (wait == null || !wait.isFinite) {
          throw const FormatException('--wait takes a number of seconds');
        }
        return await _run(places, todo, wait, say);
      case ArgResults(name: 'sync', rest: []):
        final changed = await syncUnits(places, systemctl);
        say.writeln('INFO watch list ${changed ? 'rewritten' : 'unchanged'}');
        return 0;
      default:
        throw const FormatException('run or sync?');
    }
  } on FormatException catch (error) {
    say.writeln('feedback-inbox: ${error.message}\n\n$_usage');
    return 2;
  } on FileSystemException catch (error) {
    say.writeln('ERROR $error');
    return 1;
  } on ProcessException catch (error) {
    say.writeln('ERROR sync failed: $error');
    return 1;
  }
}

Future<int> _run(Paths paths, Todo? todo, double wait, StringSink say) async {
  final own = todo == null ? McpTodo(paths.server, paths.token) : null;
  // A second run waits for the lock, then finds the markers.
  final results = await withLock(
    paths.lock.path,
    () => runSettled(
      paths.data,
      Importer(todo ?? own!, paths.sources),
      Duration(microseconds: (wait * 1000000).round()),
    ),
  );
  own?.close();
  for (final (:bundle, :outcome, :task, :why) in results) {
    switch (outcome) {
      case Outcome.failed:
        say.writeln('ERROR failed ${bundle.path}: $why');
      case Outcome.imported || Outcome.pending:
        say.writeln('INFO ${outcome.name} ${bundle.path} ${task ?? ''}');
      case Outcome.skipped:
    }
  }
  return results.any((result) => result.outcome == Outcome.failed) ? 1 : 0;
}

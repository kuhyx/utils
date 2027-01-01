import 'dart:io';

import 'package:app_errors/src/ingest.dart';
import 'package:app_errors/src/rtdb.dart';
import 'package:app_errors/src/store.dart';
import 'package:args/args.dart';
import 'package:kuhy_credit_dart/kuhy_credit_dart.dart';

final ArgParser _ingestOptions = ArgParser()
  ..addFlag('keep', negatable: false, help: 'leave RTDB entries in place')
  ..addFlag('no-rtdb', negatable: false, help: 'read the local spool only')
  ..addOption(
    'session',
    defaultsTo: defaultSession,
    help: 'seeded crdt-sync credential store',
  );

final ArgParser _parser = ArgParser()
  ..addFlag('help', abbr: 'h', negatable: false, help: 'show this text')
  ..addCommand('ingest', _ingestOptions)
  ..addCommand('resolve');

String get _usage =>
    '''
usage: app-errors ingest [--keep] [--no-rtdb] [--session SESSION]
       app-errors resolve <app> <signature>

ingest   read RTDB and the spool, write the board reports
${_ingestOptions.usage}
resolve  mark an error fixed (a newer build reopens it)

${creditLine()}''';

/// Runs the command in [arguments] and returns the exit code.
Future<int> runIngestCommand(
  List<String> arguments, {
  Paths? paths,
  StringSink? out,
  StringSink? err,
}) async {
  final say = out ?? stdout;
  final complain = err ?? stderr;
  final files = paths ?? Paths.ofUser();
  try {
    final options = _parser.parse(arguments);
    if (options.flag('help')) {
      say.writeln(_usage);
      return 0;
    }
    switch (options.command) {
      case ArgResults(name: 'ingest', rest: []) && final run:
        final (:merged, :rtdbError) = await _ingest(files, run);
        say.writeln('app-errors: $merged new');
        if (rtdbError == null) return 0;
        complain.writeln('app-errors: RTDB: $rtdbError');
        return 1;
      case ArgResults(name: 'resolve', rest: [final app, final signature]):
        if (await _resolve(files, app, signature)) return 0;
        complain.writeln('app-errors: unknown error $app $signature');
        return 1;
      default:
        complain.writeln(_usage);
        return 2;
    }
  } on ArgParserException catch (error) {
    complain.writeln('app-errors: ${error.message}\n\n$_usage');
    return 2;
  } on FormatException catch (error) {
    complain.writeln('app-errors: ${error.message}');
    return 1;
  }
}

Future<Summary> _ingest(Paths paths, ArgResults options) async {
  Rtdb? db;
  String? failure;
  if (!options.flag('no-rtdb')) {
    try {
      db = await Rtdb.open(session: options.option('session')!);
    } on RtdbException catch (error) {
      failure = error.message;
    }
  }
  try {
    final done = await ingest(paths, db, keep: options.flag('keep'));
    return (merged: done.merged, rtdbError: failure ?? done.rtdbError);
  } finally {
    db?.close();
  }
}

Future<bool> _resolve(Paths paths, String app, String signature) async {
  final state = ErrorState.load(paths.state);
  // Six digits always: times are compared as text.
  final time = DateTime.now().toUtc();
  final now =
      '${time.toIso8601String().substring(0, 20)}'
      '${'${time.microsecondsSinceEpoch % 1000000}'.padLeft(6, '0')}Z';
  if (!state.resolve(app, signature, now: now)) return false;
  await state.save(paths.state);
  await state.writeReports(paths.reports);
  return true;
}

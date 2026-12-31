import 'dart:io';

import 'package:args/args.dart';
import 'package:freedays/src/pool/pool.dart';
import 'package:freedays/src/pool/sync.dart';
import 'package:kuhy_credit_dart/kuhy_credit_dart.dart';

/// The exit code of a command that worked, or of a "yes".
const int exitOk = 0;

/// The exit code of a refusal, or of a "no".
const int exitRefused = 1;

/// The exit code of input that makes no sense.
const int exitBadInput = 2;

/// One subcommand of a pool program.
class PoolCommand {
  /// Runs [run] for the arguments that [parser] reads.
  ///
  /// [days] is how many plain arguments it takes: the least and the most, or
  /// no most at all.
  PoolCommand({
    required this.help,
    required this.run,
    this.usage = '',
    this.days = (0, 0),
    ArgParser? parser,
  }) : parser = parser ?? ArgParser();

  /// What it does, in one line.
  final String help;

  /// Its plain arguments, as the usage line shows them.
  final String usage;

  /// The least and the most plain arguments.
  final (int, int?) days;

  /// Its options.
  final ArgParser parser;

  /// Does the work and returns the exit code.
  final Future<int> Function(ArgResults arguments) run;
}

/// Runs the subcommand of [arguments] and returns the exit code.
///
/// [isRefusal] knows the refusals of the pool. Every other error is a bug and
/// goes on up, with its trace.
Future<int> runPoolCommand(
  List<String> arguments, {
  required String program,
  required String description,
  required Map<String, PoolCommand> commands,
  required bool Function(Object error) isRefusal,
  required StringSink out,
  required StringSink err,
}) async {
  final usage = 'usage: $program [-h] {${commands.keys.join(',')}} ...';
  final parser = ArgParser()..addFlag('help', abbr: 'h', negatable: false);
  for (final MapEntry(:key, :value) in commands.entries) {
    value.parser.addFlag(
      'help',
      abbr: 'h',
      negatable: false,
      help: 'show this text',
    );
    parser.addCommand(key, value.parser);
  }
  final ArgResults chosen;
  final PoolCommand command;
  try {
    final all = parser.parse(arguments);
    if (all.flag('help')) {
      out.writeln('$usage\n\n$description\n');
      for (final MapEntry(:key, :value) in commands.entries) {
        out.writeln('  ${key.padRight(12)}${value.help}');
      }
      out.writeln('\n${creditLine()}');
      return exitOk;
    }
    final picked = all.command;
    if (picked == null) {
      throw FormatException(
        all.rest.isEmpty
            ? 'the following arguments are required: command'
            : "invalid choice: '${all.rest.first}' "
                  '(choose from ${commands.keys.join(', ')})',
      );
    }
    chosen = picked;
    command = commands[chosen.name]!;
    if (chosen.flag('help')) {
      out
        ..writeln('usage: $program ${chosen.name} [options] ${command.usage}')
        ..writeln('\n${command.help}\n')
        ..writeln(command.parser.usage);
      return exitOk;
    }
    final (least, most) = command.days;
    if (chosen.rest.length < least) {
      throw FormatException(
        'the following arguments are required: ${command.usage}',
      );
    }
    if (most != null && chosen.rest.length > most) {
      throw FormatException(
        'unrecognized arguments: ${chosen.rest.skip(most).join(' ')}',
      );
    }
  } on FormatException catch (error) {
    err
      ..writeln(usage)
      ..writeln('$program: error: ${error.message}');
    return exitBadInput;
  }
  try {
    return await command.run(chosen);
  } on FormatException catch (error) {
    err.writeln('error: ${error.message}');
    return exitBadInput;
  } on FileSystemException catch (error) {
    err.writeln('error: $error');
    return exitRefused;
  } on Object catch (error) {
    if (error is! SyncUnavailableException &&
        error is! UnreadablePoolException &&
        !isRefusal(error)) {
      rethrow;
    }
    err.writeln('error: $error');
    return exitRefused;
  }
}

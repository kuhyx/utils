import 'dart:async';

import 'package:python_compat/arguments.dart';

/// The command line of one program.
class Words {
  /// Creates it; [usage] is the first line of the help, [more] the rest.
  const Words(this.program, this.usage, this.more, this.arguments);

  /// The name in the messages: that of the script it stands for.
  final String program;

  /// What one may type.
  final String usage;

  /// The help below it.
  final String more;

  /// How it is read.
  final Arguments arguments;

  /// Gives the values of [words] to [work]; wrong words are 2.
  Future<int> read(
    List<String> words,
    StringSink out,
    StringSink err,
    FutureOr<int> Function(Map<String, Object> values) work,
  ) async {
    final Map<String, Object> values;
    try {
      final read = arguments.read(words);
      if (read.unknown.isNotEmpty) {
        throw UsageError('unrecognized arguments: ${read.unknown.join(' ')}');
      }
      values = read.values;
    } on HelpAsked {
      out.write('usage: $program $usage\n\n$more');
      return 0;
    } on UsageError catch (error) {
      err.write('usage: $program $usage\n$program: error: ${error.message}\n');
      return 2;
    }
    return await work(values);
  }
}

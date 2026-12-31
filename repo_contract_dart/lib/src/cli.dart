import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/visibility.dart';

/// What a command line says: the flags that are on, the options with their
/// values, and the other words.
typedef Given = ({
  Set<String> on,
  Map<String, String> values,
  List<String> rest,
});

/// A command and the options it takes, read as Python's `argparse` does.
class Command {
  /// Names the command.
  const Command(
    this.name,
    this.about, {
    this.flags = const {},
    this.options = const {},
    this.needs = const {},
    this.rest = '',
    this.least = 0,
    this.most = 0,
  });

  /// Its name in the messages.
  final String name;

  /// One line for `--help`.
  final String about;

  /// Options without a value, and what each does.
  final Map<String, String> flags;

  /// Options with a value, and what each is.
  final Map<String, String> options;

  /// The options that must be given.
  final Set<String> needs;

  /// What the other words are.
  final String rest;

  /// How many other words must be there.
  final int least;

  /// How many other words may be there; -1 for any number.
  final int most;

  String get _usage => [
    'usage: $name [-h]',
    for (final flag in flags.keys) '[$flag]',
    for (final option in options.keys)
      if (needs.contains(option)) '$option VALUE' else '[$option VALUE]',
    if (rest.isNotEmpty && least > 0) rest,
    if (rest.isNotEmpty && least == 0) '[$rest]',
  ].join(' ');

  /// The words of [args], or the exit code when there is nothing to run: 0
  /// after `--help`, 2 after a wrong option.
  (Given?, int) read(List<String> args, StringSink out, StringSink err) {
    (Given?, int) wrong(String why) {
      err.writeln('$_usage\n$name: error: $why');
      return (null, 2);
    }

    final given = (
      on: <String>{},
      values: <String, String>{},
      rest: <String>[],
    );
    final all = {...flags, ...options};
    for (var i = 0; i < args.length; i++) {
      final arg = args[i];
      if (!arg.startsWith('-') || arg == '-') {
        given.rest.add(arg);
        continue;
      }
      if (arg == '--') {
        given.rest.addAll(args.skip(i + 1));
        break;
      }
      if (arg == '-h' || '--help'.startsWith(arg) && arg.length > 2) {
        final rows = all.entries.map(
          (e) => '  ${e.key.padRight(20)}${e.value}',
        );
        out.writeln('$_usage\n\n$about\n\n${rows.join('\n')}');
        return (null, 0);
      }
      final cut = arg.indexOf('=');
      final asked = cut < 0 ? arg : arg.substring(0, cut);
      final known = all.containsKey(asked)
          ? [asked]
          : [
              if (asked.length > 2)
                for (final option in all.keys)
                  if (option.startsWith(asked)) option,
            ];
      if (known.isEmpty) return wrong('unrecognized arguments: $arg');
      if (known.length > 1) return wrong('ambiguous option: $arg');
      final option = known.single;
      if (flags.containsKey(option)) {
        if (cut >= 0) return wrong('argument $option: takes no value');
        given.on.add(option);
      } else if (cut >= 0) {
        given.values[option] = arg.substring(cut + 1);
      } else if (i + 1 < args.length && !args[i + 1].startsWith('-')) {
        given.values[option] = args[++i];
      } else {
        return wrong('argument $option: expected one argument');
      }
    }
    final missing = needs.where((option) => !given.values.containsKey(option));
    if (missing.isNotEmpty || given.rest.length < least) {
      final words = [...missing, if (given.rest.length < least) rest];
      return wrong('the following arguments are required: ${words.join(', ')}');
    }
    if (most >= 0 && given.rest.length > most) {
      return wrong(
        'unrecognized arguments: ${given.rest.skip(most).join(' ')}',
      );
    }
    return (given, 0);
  }
}

/// `Path(path).expanduser().resolve()`; the current folder when [path] is
/// null.
PythonPath fullPath(String? path) {
  final home = Platform.environment['HOME'];
  final own = path != null && (path == '~' || path.startsWith('~/'));
  return PythonPath(
    resolved(own && home != null ? '$home${path.substring(1)}' : path ?? '.'),
  );
}

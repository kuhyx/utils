import 'dart:convert';
import 'dart:io';

import 'package:flutter_web_drive/src/arguments.dart';
import 'package:flutter_web_drive/src/driver.dart';
import 'package:flutter_web_drive/src/errors.dart';
import 'package:flutter_web_drive/src/state.dart';
import 'package:python_compat/python_compat.dart';

const String _usage = '''
usage: flutter_web_drive [-h] [--app APP] [--cdp-port PORT] VERB ...
''';

const String _help =
    '''
$_usage
One verb per call; the exit code is the verdict: 0 done, 1 the check failed,
2 bad arguments, 3 no browser of ours, 4 a browser that we must not drive.

  --app APP          name of the state and the folder (env FWD_APP)
  --cdp-port PORT    wins over the port that start saved

  start --url URL --profile DIR --cdp-port PORT [--unit UNIT] [--size WxH]
                     launch the headless unit on a URL
  stop               stop the unit (profile kept)
  shot [OUT] [--min-colours N]
                     screenshot the viewport; fail if it has fewer colours
  tree [--filter TEXT] [--all] [--row LABEL]
                     list semantics nodes; --all includes bare containers
  tap LABEL [--contains]
                     click a node by label
  tap-xy X Y         click at viewport coordinates
  text [VALUE] [--stdin] [--file FILE]
                     insert text into the focused field (secrets: not VALUE)
  key NAME           press Enter, Escape, Tab, Backspace, ...
  scroll DX DY [--at X Y]
                     mouse-wheel scroll
  wait LABEL [--timeout S] [--contains] [--gone] [--row LABEL] [--flag FLAG]
                     poll until a label is present (or --gone)
  eval EXPR          evaluate JS, print JSON
  console [--limit N] [--warnings] [--fail-on-error]
                     console errors since page load
  mcp                serve all of this to an agent over stdio (MCP)
''';

const Arguments _main = Arguments(
  options: {
    '--app': Option(),
    '--cdp-port': Option(kind: Kind.integer),
  },
);

const Place _label = (name: 'label', kind: Kind.text, optional: false);

const Map<String, Arguments> _verbs = {
  'start': Arguments(
    options: {
      '--url': Option(required: true),
      '--profile': Option(required: true),
      '--cdp-port': Option(kind: Kind.integer, required: true),
      '--unit': Option(),
      '--size': Option(),
    },
  ),
  'stop': Arguments(),
  'shot': Arguments(
    options: {'--min-colours': Option(kind: Kind.integer)},
    places: [(name: 'out', kind: Kind.text, optional: true)],
  ),
  'tree': Arguments(
    options: {'--filter': Option(), '--all': Option.flag(), '--row': Option()},
  ),
  'tap': Arguments(options: {'--contains': Option.flag()}, places: [_label]),
  'tap-xy': Arguments(
    places: [
      (name: 'x', kind: Kind.number, optional: false),
      (name: 'y', kind: Kind.number, optional: false),
    ],
  ),
  'text': Arguments(
    options: {'--stdin': Option.flag(), '--file': Option()},
    places: [(name: 'value', kind: Kind.text, optional: true)],
  ),
  'key': Arguments(places: [(name: 'name', kind: Kind.text, optional: false)]),
  'scroll': Arguments(
    options: {'--at': Option(kind: Kind.number, values: 2)},
    places: [
      (name: 'dx', kind: Kind.number, optional: false),
      (name: 'dy', kind: Kind.number, optional: false),
    ],
  ),
  'wait': Arguments(
    options: {
      '--timeout': Option(kind: Kind.number),
      '--contains': Option.flag(),
      '--gone': Option.flag(),
      '--row': Option(),
      '--flag': Option(),
    },
    places: [_label],
  ),
  'eval': Arguments(places: [(name: 'expr', kind: Kind.text, optional: false)]),
  'console': Arguments(
    options: {
      '--limit': Option(kind: Kind.integer),
      '--warnings': Option.flag(),
      '--fail-on-error': Option.flag(),
    },
  ),
};

/// Text as Python reads it: UTF-8, every line ends in `\n`, and one end of
/// line at the end goes.
String _typed(List<int> bytes, String from) {
  final String text;
  try {
    text = utf8.decode(bytes).replaceAll(RegExp(r'\r\n?'), '\n');
  } on FormatException {
    throw DriveError('text', '$from is not UTF-8', exitUsage);
  }
  return text.endsWith('\n') ? text.substring(0, text.length - 1) : text;
}

/// The text in the file [path], for secrets.
String textOfFile(String path) {
  final shown = PythonPath(path);
  try {
    return _typed(File(shown.text).readAsBytesSync(), shown.text);
  } on FileSystemException catch (error) {
    final why = error.osError?.message ?? error.message;
    throw DriveError('text', 'cannot read $shown: $why', exitUsage);
  }
}

Future<String> _run(
  Driver driver,
  String verb,
  Map<String, Object> values,
  Stream<List<int>> input,
) async {
  bool has(String name) => values.containsKey(name);
  String? text(String name) => values[name] as String?;
  double number(String name) => values[name]! as double;
  switch (verb) {
    case 'start':
      return await driver.start(
        url: text('--url')!,
        profile: text('--profile')!,
        cdpPort: values['--cdp-port']! as int,
        unit: text('--unit'),
        size: text('--size') ?? '1400x1000',
      );
    case 'stop':
      return await driver.stop();
    case 'shot':
      return await driver.shot(
        out: text('out'),
        minColours: values['--min-colours'] as int? ?? 0,
      );
    case 'tree':
      return await driver.tree(
        filter: text('--filter'),
        all: has('--all'),
        row: text('--row'),
      );
    case 'tap':
      return await driver.tap(text('label')!, contains: has('--contains'));
    case 'tap-xy':
      return await driver.tapAt(number('x'), number('y'));
    case 'text':
      if (text('--file') case final String path) {
        return await driver.text(textOfFile(path));
      }
      if (has('--stdin')) {
        final bytes = [for (final part in await input.toList()) ...part];
        return await driver.text(_typed(bytes, 'stdin'));
      }
      if (text('value') case final String value) {
        return await driver.text(value);
      }
      throw const DriveError(
        'text',
        'text needs a value, --stdin or --file',
        exitUsage,
      );
    case 'key':
      return await driver.key(text('name')!);
    case 'scroll':
      final at = values['--at'] as List<Object>?;
      return await driver.scroll(
        number('dx'),
        number('dy'),
        at: at == null ? null : (at[0] as double, at[1] as double),
      );
    case 'wait':
      return await driver.wait(
        text('label')!,
        timeout: values['--timeout'] as double? ?? 10,
        contains: has('--contains'),
        gone: has('--gone'),
        flag: text('--flag'),
        row: text('--row'),
      );
    case 'eval':
      return await driver.eval(text('expr')!);
    default:
      return await driver.console(
        limit: values['--limit'] as int? ?? 20,
        warnings: has('--warnings'),
        failOnError: has('--fail-on-error'),
      );
  }
}

/// Runs the one verb in [arguments] and returns the exit code. What failed is
/// one line on [err].
Future<int> runFlutterWebDrive(
  List<String> arguments, {
  required StringSink out,
  required StringSink err,
  Stream<List<int>>? input,
  Map<String, String>? environment,
}) async {
  final around = environment ?? Platform.environment;
  final String verb;
  final Map<String, Object> values;
  final Map<String, Object> shared;
  try {
    final (values: first, :rest, :unknown) = _main.read(
      arguments,
      stopAtPlace: true,
    );
    shared = first;
    if (rest.isEmpty) {
      throw const UsageError('the following arguments are required: verb');
    }
    verb = rest.first;
    final reader = _verbs[verb];
    if (reader == null) {
      throw UsageError(
        'argument verb: invalid choice: ${pythonReprOf(verb)} '
        '(choose from ${_verbs.keys.map(pythonReprOf).join(', ')})',
      );
    }
    final own = reader.read(rest.sublist(1));
    values = own.values;
    final strange = [...unknown, ...own.unknown];
    if (strange.isNotEmpty) {
      throw UsageError('unrecognized arguments: ${strange.join(' ')}');
    }
  } on HelpAsked {
    out.write(_help);
    return 0;
  } on UsageError catch (error) {
    err
      ..write(_usage)
      ..writeln('flutter_web_drive: ${error.message}');
    return exitUsage;
  }
  final driver = Driver(
    shared['--app'] as String? ?? around['FWD_APP'] ?? 'default',
    cdpPort: shared['--cdp-port'] as int?,
    root: artefactRoot(around),
  );
  try {
    out.writeln(await _run(driver, verb, values, input ?? stdin));
    return 0;
  } on DriveError catch (error) {
    err.writeln('flutter_web_drive: $error');
    return error.code;
  }
}

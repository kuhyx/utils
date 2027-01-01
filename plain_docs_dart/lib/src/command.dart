import 'dart:io';

import 'package:plain_docs/src/checker.dart';
import 'package:plain_docs/src/parse.dart';
import 'package:plain_docs/src/scope.dart';
import 'package:python_compat/python_compat.dart';

const String _usage =
    'usage: plain-docs [-h] [--lang {auto,en,pl}] [--staged | --changed]\n'
    '                  [--show-pass] [paths ...]';
const String _help =
    '''
$_usage

Checks that docs for humans use plain words. A path is a file or a folder; a
folder means each human doc in it, and no path means this folder. Files that no
human reads (CLAUDE.md, skills, code of others) are skipped.

options:
  -h, --help            show this help message and exit
  --lang {auto,en,pl}   read each line in this language
  --staged              lines a commit adds
  --changed             lines changed since HEAD
  --show-pass           print passing units too

Exit code 0 when each line passes, 1 when one fails, 2 on bad usage.''';

const List<String> _flags = [
  '--help', '--lang', '--staged', '--changed', '--show-pass', //
];

typedef _Asked = ({List<String> paths, String lang, Mode mode, bool show});

/// Reads [args]; null means help. Throws a [FormatException] for bad ones.
_Asked? _read(List<String> args) {
  final paths = <String>[];
  var (lang, mode, show) = ('auto', Mode.all, false);
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--') {
      paths.addAll(args.skip(i + 1));
      break;
    }
    if (arg == '-h') return null;
    if (!arg.startsWith('-') || arg == '-') {
      paths.add(arg);
      continue;
    }
    final cut = arg.indexOf('=');
    final name = cut < 0 ? arg : arg.substring(0, cut);
    final known = name.startsWith('--')
        ? [..._flags.where((flag) => flag.startsWith(name))]
        : const <String>[];
    if (known.length != 1) {
      throw FormatException(
        known.isEmpty
            ? 'unrecognized arguments: $arg'
            : 'ambiguous option: $arg could match ${known.join(', ')}',
      );
    }
    final flag = known.single;
    if (flag == '--lang') {
      if (cut < 0 && ++i == args.length) {
        throw const FormatException('argument --lang: expected one argument');
      }
      lang = cut < 0 ? args[i] : arg.substring(cut + 1);
      if (!const ['auto', 'en', 'pl'].contains(lang)) {
        throw FormatException(
          "argument --lang: invalid choice: '$lang' "
          '(choose from auto, en, pl)',
        );
      }
      continue;
    }
    if (cut >= 0) {
      final value = pythonReprOf(arg.substring(cut + 1));
      throw FormatException('argument $flag: ignored explicit argument $value');
    }
    switch (flag) {
      case '--help':
        return null;
      case '--show-pass':
        show = true;
      default:
        final next = flag == '--staged' ? Mode.staged : Mode.changed;
        if (mode != Mode.all && mode != next) {
          throw FormatException(
            'argument $flag: not allowed with argument --${mode.name}',
          );
        }
        mode = next;
    }
  }
  return (paths: paths, lang: lang, mode: mode, show: show);
}

/// Runs [work] with a [Checker]; what stops it is one line and exit code 1,
/// never a pass.
Future<int> guarded(
  Map<String, String> environment,
  void Function(String line) err,
  Future<int> Function(Checker checker) work,
) async {
  final checker = Checker(environment);
  try {
    return await work(checker);
  } on ParserFailed catch (e) {
    err('Error: ${e.message}');
  } on FormatException catch (e) {
    err('Error: ${e.message}');
  } on FileSystemException catch (e) {
    err('Error: $e');
  } finally {
    await checker.close();
  }
  return 1;
}

/// The command `plain-docs`: the exit code of a run with [args].
Future<int> runPlainDocs(
  List<String> args,
  Map<String, String> environment, {
  required void Function(String line) out,
  required void Function(String line) err,
}) {
  final _Asked? asked;
  try {
    asked = _read(args);
  } on FormatException catch (e) {
    err('$_usage\nplain-docs: error: ${e.message}');
    return Future.syncValue(2);
  }
  if (asked == null) {
    out(_help);
    return Future.syncValue(0);
  }
  final (:paths, :lang, :mode, :show) = asked;
  return guarded(environment, err, (checker) async {
    final files = [
      for (final path in paths.isEmpty ? ['.'] : paths)
        if (FileSystemEntity.isDirectorySync(path))
          ...docsIn(PythonPath(path))
        else if (FileSystemEntity.isFileSync(path))
          if (PythonPath(path) case final file when isHumanDoc(file)) file,
    ];
    var total = 0;
    for (final path in files) {
      final int checked;
      final int fails;
      if (show) {
        final findings = await checker.all(path, lang);
        findings.map((finding) => '$finding').forEach(out);
        checked = findings.length;
        fails = findings.where((finding) => finding.fails).length;
      } else {
        final found = await checker.failures(path, lang, mode);
        found.failures.map((finding) => '$finding').forEach(out);
        checked = found.checked;
        fails = found.failures.length;
      }
      total += fails;
      if (checked > 0) out('$path: ${checked - fails}/$checked units pass');
    }
    if (total == 0) return 0;
    out(
      '\n$total line(s) break the plain rules. Rewrite them: short words, '
      'lines of 14 words or less, active voice, subject-verb-object. '
      'See ~/src/utils/plain_docs/README.md.',
    );
    return 1;
  });
}

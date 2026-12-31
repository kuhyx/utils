import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:todo_hooks/src/check_run.dart';
import 'package:todo_hooks/src/client.dart';
import 'package:todo_hooks/src/context.dart';
import 'package:todo_hooks/src/git.dart';
import 'package:todo_hooks/src/notes.dart';
import 'package:todo_hooks/src/trust.dart';

const Duration _limit = Duration(seconds: 55);
const String _usage =
    'usage: scripts/todo_hooks.sh sweep '
    '[--dry-run] [--report PATH] [--trust-file PATH]';

/// What a sweep can find out about a note.
enum _Outcome { pass, fail, timeout, untrusted, manual, nolocal, skip }

/// At night: which open notes have a check that passes already. 0; 1 without a
/// server; 2 for wrong [args].
Future<int> runSweep(Context context, List<String> args) async {
  final given = _read(args);
  if (given == null) {
    context.out(_usage);
    return 2;
  }
  final (:dry, :report, :trust) = given;
  final allowed = Trust(trust == null ? context.trustFile : PythonPath(trust));
  final repos = await _repos(context);
  final found = <(_Outcome, String)>[];
  final List<Row> rows;
  McpClient? client;
  try {
    client = context.client();
    rows = rowsOf(await client.call('list_tasks', {'status': 'open'}));
    for (final row in rows) {
      final label = '${row.id} ${row.repo} ${row.title}';
      final root = repos[row.repo];
      if (root == null) {
        found.add((_Outcome.nolocal, label));
        continue;
      }
      final Note note;
      try {
        note = Note(await client.call('get_task', {'id': row.id}));
      } on McpToolError {
        continue;
      }
      found.add((await _judge(context, note, root, allowed, dry: dry), label));
    }
  } on McpError catch (error) {
    context.say('sweep failed: $error');
    return 1;
  } finally {
    await client?.close();
  }
  final lines = _lines(rows.length, found, dry: dry);
  _write(report == null ? context.reportFile : PythonPath(report), lines);
  lines.forEach(context.out);
  return 0;
}

Future<_Outcome> _judge(
  Context context,
  Note note,
  PythonPath root,
  Trust allowed, {
  required bool dry,
}) async {
  if (note.done || note.check.isEmpty) return _Outcome.skip;
  if (note.manual) return _Outcome.manual;
  if (!allowed.allows(note.check)) return _Outcome.untrusted;
  if (dry) return _Outcome.pass;
  final result = await runCheck(
    context,
    note.check,
    root,
    limit: _limit,
    wrapper: context.capped,
  );
  if (result.late) return _Outcome.timeout;
  return result.passed ? _Outcome.pass : _Outcome.fail;
}

List<String> _lines(
  int total,
  List<(_Outcome, String)> found, {
  required bool dry,
}) {
  List<String> all(_Outcome wanted) => [
    for (final (outcome, label) in found)
      if (outcome == wanted) label,
  ];
  int count(_Outcome wanted) => all(wanted).length;
  final rest =
      '${count(_Outcome.untrusted)} untrusted, '
      '${count(_Outcome.manual)} manual, '
      '${count(_Outcome.nolocal)} no local repo';
  final passed = count(_Outcome.pass);
  final swept =
      '# swept $total open notes: $passed pass, '
      '${count(_Outcome.fail)} fail, '
      '${count(_Outcome.timeout)} timeout, $rest';
  return [
    for (final label in all(_Outcome.pass)) '${dry ? 'would-run ' : ''}$label',
    for (final label in all(_Outcome.manual)) '# close by hand: $label',
    if (dry)
      '# dry-run: $total open notes: $passed would run, $rest'
    else
      swept,
  ];
}

/// The checkouts right under the folder with all repos, by the name that their
/// notes carry. The last of two with one name wins.
Future<Map<String, PythonPath>> _repos(Context context) async {
  final folder = Directory(context.sources.text);
  if (!folder.existsSync()) return const {};
  final children = [
    for (final child in folder.listSync()) PythonPath(child.path),
  ]..sort((a, b) => a.compareTo(b));
  return {
    for (final child in children)
      if (FileSystemEntity.typeSync((child / '.git').text) !=
          FileSystemEntityType.notFound)
        await Repo.at(context, child).noteName(): child,
  };
}

void _write(PythonPath report, List<String> lines) {
  Directory(report.parent.text).createSync(recursive: true);
  final draft = File((report.parent / '.report-$pid').text)..createSync();
  onlyMine(draft.path);
  draft
    ..writeAsStringSync('${lines.join('\n')}\n')
    ..renameSync(report.text);
}

typedef _Given = ({bool dry, String? report, String? trust});

/// Reads [args] as argparse does: a name may be cut short, a value may stand
/// after `=`. Null when they are wrong.
_Given? _read(List<String> args) {
  const names = ['--dry-run', '--report', '--trust-file'];
  final values = <String, String>{};
  for (var i = 0; i < args.length; i++) {
    final sign = args[i].indexOf('=');
    final typed = sign < 0 ? args[i] : args[i].substring(0, sign);
    if (typed.length < 3) return null;
    final fits = names.where((name) => name.startsWith(typed)).toList();
    if (fits.length != 1) return null;
    final name = fits.single;
    if (name == '--dry-run') {
      if (sign >= 0) return null;
      values[name] = '';
    } else if (sign >= 0) {
      values[name] = args[i].substring(sign + 1);
    } else {
      if (++i == args.length || _isOption(args[i])) return null;
      values[name] = args[i];
    }
  }
  return (
    dry: values.containsKey('--dry-run'),
    report: values['--report'],
    trust: values['--trust-file'],
  );
}

final RegExp _number = RegExp(r'^-(?:\d+|\d*\.\d+)$');

bool _isOption(String word) =>
    word.startsWith('-') &&
    word != '-' &&
    !word.contains(' ') &&
    !_number.hasMatch(word);

import 'dart:convert';
import 'dart:io';

import 'package:plain_docs/src/checker.dart';
import 'package:plain_docs/src/command.dart';
import 'package:plain_docs/src/scope.dart';
import 'package:python_compat/python_compat.dart';

const Set<String> _tools = {'Write', 'Edit', 'MultiEdit'};
const int _mostLines = 30;

String? _fileOf(String event) {
  try {
    if (jsonDecode(event) case {
      'tool_name': final String tool,
      'tool_input': {'file_path': final String path},
    } when _tools.contains(tool)) {
      return path;
    }
  } on FormatException {
    // No event of Claude Code.
  }
  return null;
}

String _report(PythonPath path, List<Finding> failures) {
  final more = failures.length - _mostLines;
  final lines = [
    for (final failure in failures.take(_mostLines)) '$failure',
    if (more > 0) '... and $more more; run: plain-docs --changed $path',
  ];
  return 'plain-docs: ${failures.length} line(s) you wrote in $path break the '
      'plain rules.\n'
      'A human reads this file, so fix each line before you go on:\n'
      '- English: one-syllable words from the top 10k list; Polish: 3 '
      'syllables at most.\n'
      '- Glossary terms pass at any length '
      '(plain_docs/data/glossary_*.yaml, repo .plain-docs.yaml).\n'
      '- Each line has 14 words or less, uses the active voice, and has a '
      'subject, a verb, and an object.\n'
      '- Do not cut facts to pass: split the line, or pick short words that '
      'keep the sense.\n\n'
      '${lines.join('\n')}'
      '\n\nCheck again with: plain-docs --changed $path';
}

/// The hook of Claude Code after a Write or an Edit; [event] is its JSON.
///
/// Lines that fail go to [out] as a block, or with [rewake] to [err] with exit
/// code 2, which wakes the session.
Future<int> runHook(
  String event,
  Map<String, String> environment, {
  required bool rewake,
  required void Function(String line) out,
  required void Function(String line) err,
}) => guarded(environment, err, (checker) async {
  final file = _fileOf(event);
  if (file == null || !FileSystemEntity.isFileSync(file)) return 0;
  final path = PythonPath(file);
  if (!isHumanDoc(path) || !checker.git.holds(path)) return 0;
  final found = await checker.failures(path, 'auto', Mode.changed);
  if (found.failures.isEmpty) return 0;
  final report = _report(path, found.failures);
  if (rewake) {
    err(report);
    return 2;
  }
  out(pythonJsonEncode({'decision': 'block', 'reason': report}));
  return 0;
});

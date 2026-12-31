import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:todo_hooks/src/client.dart';
import 'package:todo_hooks/src/context.dart';
import 'package:todo_hooks/src/git.dart';
import 'package:todo_hooks/src/notes.dart';

/// The time a session waits at most.
const Duration sessionBudget = Duration(milliseconds: 800);
const int _most = 10;

/// The open notes of [repo] in ten lines at most.
List<String> summary(String repo, List<Row> rows) {
  if (rows.isEmpty) return const [];
  final shown = rows.take(rows.length < _most ? rows.length : _most - 2);
  return [
    'Open todo tasks for $repo (${rows.length}):',
    for (final row in shown) '- ${row.id} ${row.title}',
    if (shown.length < rows.length)
      '… +${rows.length - shown.length} more: list_tasks(repo="$repo")',
  ];
}

Future<String> _folder(Context context) async {
  try {
    final told = pythonJsonDecode(await context.read());
    if (told case {'cwd': final String folder} when folder.isNotEmpty) {
      return folder;
    }
  } on FormatException {
    // Then it is the folder the hook runs in.
  }
  return context.folder;
}

/// At the start of a Claude session: shows the open notes of its repo. Always
/// 0, and quiet on any trouble.
Future<int> runSessionStart(Context context) async {
  McpClient? client;
  try {
    final repo = await Repo.around(context, await _folder(context));
    if (repo == null || await repo.origin() == null) return 0;
    final name = await repo.noteName();
    client = context.client();
    final open = await client.call('list_tasks', {
      'repo': name,
      'status': 'open',
    });
    await client.close();
    summary(name, rowsOf(open)).forEach(context.out);
  } on McpError {
    await client?.close();
  } on IOException {
    await client?.close();
  }
  return 0;
}

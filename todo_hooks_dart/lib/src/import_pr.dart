import 'package:python_compat/python_compat.dart';
import 'package:todo_hooks/src/client.dart';
import 'package:todo_hooks/src/context.dart';
import 'package:todo_hooks/src/git.dart';
import 'package:todo_hooks/src/github.dart';
import 'package:todo_hooks/src/notes.dart';

const int _most = 30;
const String _usage =
    'usage: scripts/todo_hooks.sh import-pr '
    'post-merge | post-rewrite [rebase] | --range A..B';

final RegExp _heading = pythonRegExp(r'^#{1,6}\s*todo:?\s*$', ignoreCase: true);
final RegExp _bullet = pythonRegExp(r'^\s*[-*]\s+(.*\S)\s*$');
final RegExp _checked = pythonRegExp(
  r'^(.*?)\s*\|\s*done_check:\s*(.*)$',
  ignoreCase: true,
);
final RegExp _space = pythonRegExp(r'\s+');

/// A note that a pull request asks for; the check may be empty.
typedef TodoItem = ({String title, String check});

/// The `- title | done_check: command` lines under a `## Todo:` heading, up to
/// the first line that is something else.
List<TodoItem> todoItems(String body) {
  final items = <TodoItem>[];
  var inside = false;
  for (final line in pythonSplitLines(body)) {
    if (!inside) {
      inside = _heading.hasMatch(line);
    } else if (_bullet.firstMatch(line) case final bullet?) {
      final found = _checked.firstMatch(bullet[1]!);
      final title = pythonStrip(found?[1] ?? bullet[1]!);
      final check = pythonStrip(found?[2] ?? '');
      if (title.isNotEmpty) items.add((title: title, check: check));
    } else if (pythonStrip(line).isNotEmpty) {
      break;
    }
  }
  return items;
}

/// After a pull: adds a note for each open end in the pull requests of the new
/// commits. 0, or 2 for wrong [args].
Future<int> runImport(Context context, List<String> args) async {
  final repo = await Repo.around(context, context.folder);
  final List<String>? commits;
  switch (args) {
    case ['--range', final range]:
      commits = await repo?.commits(range, most: _most);
    case [] || ['post-merge', ...]:
      commits = await repo?.commits('ORIG_HEAD..HEAD', most: _most);
    case ['post-rewrite', ...final rest]:
      final command =
          rest.firstOrNull ?? context.environment['PRE_COMMIT_REWRITE_COMMAND'];
      // Git may say nothing here, and a hook never waits for long.
      final pairs = await context.read(patience: const Duration(seconds: 1));
      commits = command == 'rebase' ? await _rebased(repo, pairs) : null;
    default:
      context.out(_usage);
      return 2;
  }
  if (repo != null && commits != null && commits.isNotEmpty) {
    await _import(context, repo, commits);
  }
  return 0;
}

/// The new commits after a rebase, with those in the `old new` lines of git.
Future<List<String>?> _rebased(Repo? repo, String pairs) async {
  if (repo == null) return null;
  final commits = await repo.commits('ORIG_HEAD..HEAD', most: _most);
  for (final line in pythonSplitLines(pairs)) {
    if (pythonStrip(line).split(_space) case [
      _,
      final now,
      ...,
    ] when !commits.contains(now)) {
      commits.add(now);
    }
  }
  return commits.take(_most).toList();
}

Future<void> _import(Context context, Repo repo, List<String> commits) async {
  final slug = slugOf(await repo.origin() ?? '');
  if (slug == null) {
    context.say('no GitHub origin; PR import skipped');
    return;
  }
  final name = await repo.noteName();
  final seen = <int>{};
  McpClient? client;
  try {
    for (final commit in commits) {
      for (final pull in await pullRequestsOf(context, slug, commit)) {
        final items = todoItems(pull.body);
        if (!pull.merged || items.isEmpty || !seen.add(pull.number)) continue;
        client ??= context.client();
        var added = 0;
        for (final item in items) {
          if (await _add(client, name, pull.number, item)) added++;
        }
        if (added > 0) {
          context.say('imported $added task(s) from PR #${pull.number}');
        }
      }
    }
  } on GhError catch (error) {
    context.say('warning: gh unavailable ($error); PR import skipped');
  } on McpError catch (error) {
    context.say('warning: $error; PR import skipped');
  } finally {
    await client?.close();
  }
}

/// Adds a note for [item]; false when there is one already.
Future<bool> _add(
  McpClient client,
  String repo,
  int number,
  TodoItem item,
) async {
  final found = await client.call('search_tasks', {'query': 'PR #$number'});
  if (rowsOf(found).any((r) => r.repo == repo && r.title == item.title)) {
    return false;
  }
  await client.call('add_task', {
    'repo': repo,
    'title': item.title,
    'body': 'PR $repo#$number',
    'priority': 'medium',
    if (item.check.isNotEmpty) 'done_check': item.check,
  });
  return true;
}

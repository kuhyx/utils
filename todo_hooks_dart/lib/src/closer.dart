import 'package:todo_hooks/src/check_run.dart';
import 'package:todo_hooks/src/client.dart';
import 'package:todo_hooks/src/context.dart';
import 'package:todo_hooks/src/git.dart';
import 'package:todo_hooks/src/notes.dart';
import 'package:todo_hooks/src/trust.dart';

// The whole hook has 10 s. A slower check stays open, and the sweep of the
// night, which gives it 55 s, tells about it.
const Duration _limit = Duration(seconds: 7);

/// After a commit: closes each note of its `Todo:` trailers whose check
/// passes. Always 0, as the commit is there already.
Future<int> runCloser(Context context) async {
  final repo = await Repo.around(context, context.folder);
  final ids = await repo?.todoIds() ?? const [];
  if (repo == null || ids.isEmpty) return 0;
  McpClient? client;
  try {
    client = context.client();
    for (final id in ids) {
      context.say(await _close(context, repo, id, client));
    }
  } on McpError catch (error) {
    context.say('warning: $error; nothing closed');
  } finally {
    await client?.close();
  }
  return 0;
}

/// Why nobody but kuhy may close [note]; null when its check may run.
Future<String?> _refusal(Context context, Repo repo, Note note) async {
  final id = short(note.id);
  final here = await repo.noteName();
  if (note.done) return '$id already done';
  if (note.repo != here) {
    final other = note.repo ?? '';
    final owner = other.isEmpty ? 'no repo' : other;
    return '$id belongs to $owner, not $here; left open';
  }
  if (note.manual) return '$id close by hand (Check: manual)';
  if (note.check.isEmpty) return '$id has no done_check; close by hand';
  if (Trust(context.trustFile).allows(note.check)) return null;
  return '$id untrusted done_check; run: '
      '~/src/utils/scripts/todo_hooks.sh trust $id';
}

/// Closes the note [asked] when it can; what happened, in one line.
Future<String> _close(
  Context context,
  Repo repo,
  String asked,
  McpClient client,
) async {
  final Note note;
  try {
    note = Note(await client.call('get_task', {'id': asked}));
  } on McpToolError catch (error) {
    return '${short(asked)} not found: $error';
  }
  if (await _refusal(context, repo, note) case final refusal?) return refusal;
  final id = short(note.id);
  final result = await runCheck(context, note.check, repo.root, limit: _limit);
  if (!result.passed) return '$id left open: done_check ${result.words}';
  final commit = await repo.git(['rev-parse', '--short=7', 'HEAD']) ?? '';
  try {
    await client.call('close_task', {
      'id': note.id,
      'evidence': '$commit done_check exit 0',
    });
  } on McpToolError catch (error) {
    return '$id close failed: $error';
  }
  return 'closed $id';
}

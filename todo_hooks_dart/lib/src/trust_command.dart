import 'package:todo_hooks/src/client.dart';
import 'package:todo_hooks/src/context.dart';
import 'package:todo_hooks/src/notes.dart';
import 'package:todo_hooks/src/trust.dart';

const String _usage = 'usage: scripts/todo_hooks.sh trust <id8> | --seed-open';

/// Lets the check of one note run here, or of all that are open now.
Future<int> runTrust(Context context, List<String> args) async {
  if (args.length != 1) {
    context.out(_usage);
    return 2;
  }
  McpClient? client;
  try {
    client = context.client();
    return args.single == '--seed-open'
        ? await _all(context, client)
        : await _one(context, client, args.single);
  } on McpError catch (error) {
    context.say('trust failed: $error');
    return 1;
  } finally {
    await client?.close();
  }
}

Future<int> _one(Context context, McpClient client, String id) async {
  final Note note;
  try {
    note = Note(await client.call('get_task', {'id': id}));
  } on McpToolError catch (error) {
    context.say('$id not found: $error');
    return 1;
  }
  if (note.check.isEmpty) {
    context.say('$id has no done_check; nothing to trust');
    return 1;
  }
  // The label says None for no repo, as the Python one writes it.
  Trust(
    context.trustFile,
  ).add(note.check, '${short(id)} ${note.repo ?? 'None'}');
  final hash = Trust.hash(note.check).substring(0, 12);
  context.say('trusted ${short(id)} (sha256 $hash)');
  return 0;
}

Future<int> _all(Context context, McpClient client) async {
  final rows = rowsOf(await client.call('list_tasks', {'status': 'open'}));
  final trust = Trust(context.trustFile);
  var added = 0;
  for (final row in rows) {
    final note = Note(await client.call('get_task', {'id': row.id}));
    if (note.check.isEmpty) continue;
    if (trust.add(note.check, '${row.id} ${row.repo}')) added++;
  }
  context.say('seeded $added new check(s) from ${rows.length} open note(s)');
  return 0;
}

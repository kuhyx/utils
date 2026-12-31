/// Wires git to the todo app: closes notes whose check passes, imports the
/// open ends of merged pull requests, sweeps, and greets a session.
library;

import 'package:todo_hooks/src/closer.dart';
import 'package:todo_hooks/src/context.dart';
import 'package:todo_hooks/src/import_pr.dart';
import 'package:todo_hooks/src/session_start.dart';
import 'package:todo_hooks/src/sweep.dart';
import 'package:todo_hooks/src/trust_command.dart';

/// How to call it.
const String usage =
    'usage: scripts/todo_hooks.sh '
    '{closer|sweep|trust|import-pr|session-start} [args]';

/// Runs one command and gives its exit code.
Future<int> runTodoHooks(List<String> args, {Context? context}) async {
  final rest = args.skip(1).toList();
  final Context here;
  switch (args.firstOrNull) {
    case 'session-start':
      here = context ?? Context.live(budget: sessionBudget);
      return await runSessionStart(here);
    case 'closer':
      here = context ?? Context.live();
      return await runCloser(here);
    case 'sweep':
      here = context ?? Context.live();
      return await runSweep(here, rest);
    case 'trust':
      here = context ?? Context.live();
      return await runTrust(here, rest);
    case 'import-pr':
      here = context ?? Context.live();
      return await runImport(here, rest);
  }
  (context ?? Context.live()).out(usage);
  return 2;
}

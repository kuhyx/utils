import 'dart:io';

import 'package:todo_hooks/todo_hooks.dart';

Future<void> main(List<String> args) async {
  final code = await runTodoHooks(args);
  await stdout.flush();
  // A pipe on stdin that nobody closes must not hold up git.
  exit(code);
}

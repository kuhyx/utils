import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:todo_hooks/src/client.dart';

/// All that a command gets from the world around it.
class Context {
  /// A context; [environment] says where the files are.
  Context(
    this.environment, {
    required this.folder,
    required this.out,
    required this.input,
    this.budget,
  });

  /// The one of this process.
  Context.live({this.budget})
    : environment = Platform.environment,
      folder = Directory.current.path,
      out = stdout.writeln,
      input = stdin;

  /// The variables of the process.
  final Map<String, String> environment;

  /// The folder it runs in.
  final String folder;

  /// Prints one line.
  final void Function(String line) out;

  /// What git or Claude tells on stdin.
  final Stream<List<int>> input;

  /// The time that all talks with the server may take together.
  final Duration? budget;

  PythonPath _place(String variable, String usual) {
    final given = environment[variable] ?? '';
    return PythonPath(given.isEmpty ? '${environment['HOME']}/$usual' : given);
  }

  /// The file with the token of the server.
  PythonPath get tokenFile =>
      _place('TODO_MCP_TOKEN_FILE', '.config/todo-mcp-client/token');

  /// The file with the checks that may run here.
  PythonPath get trustFile =>
      _place('TODO_HOOKS_TRUST_FILE', '.config/todo-hooks/trusted-checks');

  /// Where the sweep writes.
  PythonPath get reportFile =>
      _place('TODO_HOOKS_REPORT', '.local/state/todo-drift/report.txt');

  /// The folder with all repos.
  PythonPath get sources => _place('TODO_HOOKS_SRC_ROOT', 'src');

  /// The script that keeps a check from eating the machine, if it is here.
  String? get capped {
    final script = '${environment['HOME']}/.claude/scripts/capped.sh';
    return FileSystemEntity.isFileSync(script) ? script : null;
  }

  /// Prints one line with the name of the hooks in front.
  void say(String line) => out('todo-hooks: $line');

  /// A client for the server. Throws a [McpError] without a token.
  McpClient client() => McpClient(environment, tokenFile, budget: budget);

  /// All of [input], as text; empty when nothing comes in [patience].
  Future<String> read({Duration? patience}) async {
    final bytes = <int>[];
    final parts = StreamIterator(input);
    final first = parts.moveNext();
    var more = patience == null
        ? await first
        : await first.timeout(patience, onTimeout: () => false);
    while (more) {
      bytes.addAll(parts.current);
      more = await parts.moveNext();
    }
    unawaited(parts.cancel());
    return utf8.decode(bytes, allowMalformed: true);
  }
}

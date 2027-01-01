import 'dart:convert';
import 'dart:io';

import 'package:feedback_inbox/feedback_inbox.dart';

/// The MCP server of the todo app, with scripted answers.
///
/// The path of a request names one of several clients, so that two of them can
/// each get the same answers.
class FakeTodo {
  FakeTodo._(this._server) {
    _server.listen(_answer);
  }

  static Future<FakeTodo> start() async =>
      FakeTodo._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;

  /// Every request by client: its headers that matter, and its body.
  final Map<String, List<String>> requests = {};

  /// What the tools say, in turn; then `added t<number>` or `updated`.
  List<String> replies = [];

  /// What goes wrong, by the number of the request.
  final Map<int, ({int status, String body})> faults = {};

  final Map<String, int> _calls = {};

  /// Forgets what was asked.
  void reset() {
    requests.clear();
    faults.clear();
    _calls.clear();
    replies = [];
  }

  String url(String client) => 'http://127.0.0.1:${_server.port}/$client';

  Future<void> close() => _server.close(force: true);

  Future<void> _answer(HttpRequest request) async {
    final client = request.uri.pathSegments.single;
    final body = await utf8.decodeStream(request);
    final log = requests[client] ??= [];
    final fault = faults[log.length];
    String? header(String name) => request.headers.value(name);
    log.add(
      '${request.method} ${header('authorization')} ${header('accept')} '
      '${header('content-type')} ${header('mcp-session-id')} $body',
    );
    final response = request.response;
    if (fault != null) {
      response
        ..statusCode = fault.status
        ..write(fault.body);
    } else {
      final message = jsonDecode(body) as Map<String, Object?>;
      switch (message['method']) {
        case 'initialize':
          response
            ..headers.set('mcp-session-id', 's${log.length}')
            ..write('{"jsonrpc":"2.0","id":1,"result":{}}');
        case 'notifications/initialized':
          response.statusCode = HttpStatus.accepted;
        case 'tools/call':
          final call = _calls.update(client, (n) => n + 1, ifAbsent: () => 0);
          final tool = (message['params']! as Map)['name'] as String;
          final said = call < replies.length
              ? replies[call]
              : tool == 'add_task'
              ? 'added t$call to a note'
              : 'updated';
          response.headers.contentType = ContentType(
            'text',
            'event-stream',
            charset: 'utf-8',
          );
          response.write('event: message\ndata: ${toolAnswer(said)}\n\n');
      }
    }
    await response.close();
  }
}

/// The answer of a tool that said [text].
String toolAnswer(String text, {Object? isError = false}) => jsonEncode({
  'jsonrpc': '2.0',
  'id': 2,
  'result': {
    'content': [
      {'type': 'text', 'text': text},
    ],
    'isError': isError,
  },
});

/// A todo app in memory.
class MemoryTodo implements Todo {
  final List<String> log = [];

  /// What the next calls throw; null lets a call through.
  List<String?> refusals = [];

  void _check() {
    final refusal = refusals.isEmpty ? null : refusals.removeAt(0);
    if (refusal != null) throw TodoException(refusal);
  }

  @override
  Future<TaskRef> add(String repo, String title, String body) async {
    _check();
    log.add('add $repo | $title');
    return (id: 't${log.length}', merged: false);
  }

  @override
  Future<void> update(String id, String title, String body) async {
    _check();
    log.add('update $id | $title');
  }
}

/// The text of every file below [root] by its path there.
Map<String, String> filesIn(Directory root) => {
  for (final file in root.listSync(recursive: true).whereType<File>())
    file.path.substring(root.path.length + 1): latin1.decode(
      file.readAsBytesSync(),
    ),
};

/// Makes [file] old enough to be complete.
void age(File file) => file.setLastModifiedSync(
  DateTime.now().subtract(const Duration(minutes: 1)),
);

/// A complete bundle of the game [repo] below [paths].
Directory makeBundle(
  Paths paths, {
  String repo = 'my-game',
  String stamp = '2026-11-20T22-15-09-123',
  String? report =
      r'{"note": "Too dark\nsecond", "game": "tetris", "combo": "a"}',
}) {
  final feedback = Directory('${paths.data.path}/${repo}_binaries/feedback');
  final bundle = Directory('${feedback.path}/$stamp')
    ..createSync(recursive: true);
  File(
    '${feedback.path}/feedback-${stamp.substring(0, 10)}.md',
  ).writeAsStringSync(
    '## Feedback 22:15:09\n\nToo dark\n\n- Screenshot: /d/$stamp/a.png\n'
    '- Game `tetris`, combo `a`\n',
    mode: FileMode.append,
  );
  if (report != null) {
    final file = File('${bundle.path}/report.json')..writeAsStringSync(report);
    age(file);
  }
  return bundle;
}

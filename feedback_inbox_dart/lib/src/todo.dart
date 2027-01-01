import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:feedback_inbox/src/task.dart';
import 'package:http/http.dart' as http;
import 'package:python_compat/python_compat.dart';

const String _protocol = '2025-03-26';
const Duration _patience = Duration(seconds: 20);
final RegExp _reply = pythonRegExp(r'^(added|merged into|appended to) (\S+)');

/// The todo app did not take the task.
class TodoException implements Exception {
  /// With the reason in words.
  const TodoException(this.message);

  /// The reason, for the journal.
  final String message;

  @override
  String toString() => message;
}

/// The task of a call; `merged` if it went into a note that was there.
typedef TaskRef = ({String id, bool merged});

/// What the inbox needs of a todo app.
abstract interface class Todo {
  /// Makes a task in a note of its own.
  Future<TaskRef> add(String repo, String title, String body);

  /// Puts exactly [title] and [body] in the note of the task [id].
  Future<void> update(String id, String title, String body);
}

/// A client of the MCP server of the todo app: a session for every call.
class McpTodo implements Todo {
  /// Reads the token file at the first call, not now.
  McpTodo(String server, this._token, {http.Client? client})
    : _server = Uri.parse(server),
      _client = client ?? http.Client();

  final Uri _server;
  final File _token;
  final http.Client _client;

  /// Ends the connections.
  void close() => _client.close();

  /// The server keeps a new note as `<name> todos: <title>` with a section of
  /// that name; [update] then puts the exact title and body in its place.
  @override
  Future<TaskRef> add(String repo, String title, String body) async {
    final said = await _call('add_task', {
      'repo': repo,
      'title': title,
      'body': body,
      'new_note': true,
    });
    final found = _reply.firstMatch(said);
    if (found == null) {
      throw TodoException('add_task refused: ${headOf(said, 120)}');
    }
    return (id: found[2]!, merged: found[1] != 'added');
  }

  @override
  Future<void> update(String id, String title, String body) async {
    final said = await _call('update_task', {
      'id': id,
      'title': title,
      'body': body,
    });
    if (!said.startsWith('updated')) {
      throw TodoException('update_task refused: ${headOf(said, 120)}');
    }
  }

  Future<String> _call(String tool, Map<String, Object?> arguments) async {
    final text = pythonReadText(_token.path);
    if (text == null) {
      throw TodoException('token file unreadable: ${_token.path}');
    }
    final token = pythonStrip(text);
    final session = await _open(token);
    final answer = await _post(token, session, {
      'jsonrpc': '2.0',
      'id': 2,
      'method': 'tools/call',
      'params': {'name': tool, 'arguments': arguments},
    });
    return toolText(answer.body);
  }

  Future<String> _open(String token) async {
    final answer = await _post(token, null, {
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'initialize',
      'params': {
        'protocolVersion': _protocol,
        'capabilities': <String, Object?>{},
        'clientInfo': {'name': 'feedback-inbox', 'version': '0.1.0'},
      },
    });
    final session = answer.session;
    if (session == null || session.isEmpty) {
      throw const TodoException('todo server sent no session id');
    }
    await _post(token, session, {
      'jsonrpc': '2.0',
      'method': 'notifications/initialized',
    });
    return session;
  }

  Future<({String? session, String body})> _post(
    String token,
    String? session,
    Map<String, Object?> message,
  ) async {
    try {
      final answer = await _client
          .post(
            _server,
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
              'Accept': 'application/json, text/event-stream',
              'mcp-session-id': ?session,
            },
            body: utf8.encode(pythonJsonEncode(message)),
          )
          .timeout(_patience);
      if (answer.statusCode < 200 || answer.statusCode > 299) {
        throw TodoException('todo server answered HTTP ${answer.statusCode}');
      }
      return (
        session: answer.headers['mcp-session-id'],
        body: utf8.decode(answer.bodyBytes),
      );
    } on FormatException {
      throw const TodoException('unparsable MCP reply: not UTF-8');
    } on TimeoutException {
      throw const TodoException('todo server unreachable: timed out');
    } on IOException catch (error) {
      throw TodoException('todo server unreachable: $error');
    } on http.ClientException catch (error) {
      throw TodoException('todo server unreachable: ${error.message}');
    }
  }
}

/// What a tool said in the answer [body], which is JSON or a stream of events.
String toolText(String body) {
  var text = pythonStrip(body);
  if (!text.startsWith('{')) {
    text = pythonSplitLines(text)
        .where((line) => line.startsWith('data:'))
        .map((line) => pythonStrip(line.substring(5)))
        .firstWhere((data) => data.startsWith('{'), orElse: () => '');
  }
  Object? answer;
  try {
    answer = pythonJsonDecode(text);
  } on FormatException {
    answer = null;
  }
  if (answer case {
    'result':
        {'content': [{'text': final Object? text}, ...]} &&
        final Map<Object?, Object?> result,
  }) {
    final said = pythonStrOf(text);
    if (!pythonTruthOf(result['isError'])) return said;
    throw TodoException('tool refused: ${headOf(said, 120)}');
  }
  throw TodoException(
    'unparsable MCP reply: ${pythonReprOf(headOf(body, 80))}',
  );
}

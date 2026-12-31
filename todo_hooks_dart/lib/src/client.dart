import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:python_compat/python_compat.dart';

const String _usualUrl = 'http://127.0.0.1:8735/mcp';
const Duration _patience = Duration(seconds: 5);

/// Something went wrong with the todo server.
class McpError implements Exception {
  /// An error that says [message].
  const McpError(this.message);

  /// What went wrong.
  final String message;

  @override
  String toString() => message;
}

/// The server is down or slow, or does not take the token.
class McpUnavailable extends McpError {
  /// An error that says [message].
  const McpUnavailable(super.message);

  @override
  String toString() => 'todo server unavailable ($message)';
}

/// The tool ran and said no.
class McpToolError extends McpError {
  /// An error that says [message].
  const McpToolError(super.message);
}

String _token(Map<String, String> environment, PythonPath file) {
  var token = pythonStrip(environment['TODO_MCP_TOKEN'] ?? '');
  if (token.isEmpty) token = pythonStrip(pythonReadText(file.text) ?? '');
  if (token.isNotEmpty) return token;
  throw McpUnavailable('no token: set TODO_MCP_TOKEN or create ${file.text}');
}

/// One session with the todo server, over MCP on HTTP. It starts by itself at
/// the first [call]; [close] it.
class McpClient {
  /// A client for the server of `TODO_MCP_URL`.
  ///
  /// All that it does must fit in [budget].
  McpClient(
    Map<String, String> environment,
    PythonPath tokenFile, {
    this.budget,
  }) : _bearer = _token(environment, tokenFile),
       url = switch (environment['TODO_MCP_URL']) {
         null || '' => _usualUrl,
         final given => given,
       } {
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      throw McpError('unsupported MCP url: $url');
    }
    _http.findProxy = (uri) =>
        HttpClient.findProxyFromEnvironment(uri, environment: environment);
  }

  /// The address of the server.
  final String url;

  /// The time for the whole session.
  final Duration? budget;

  final String _bearer;
  final HttpClient _http = HttpClient();
  final Stopwatch _age = Stopwatch()..start();
  String? _session;
  bool _ready = false;
  int _last = 0;

  Future<(HttpHeaders, String)> _send(
    Map<String, Object?>? payload, {
    String method = 'POST',
  }) async {
    var time = _patience;
    if (budget case final budget?) {
      final left = budget - _age.elapsed;
      if (left <= Duration.zero) {
        throw const McpUnavailable('time budget exhausted');
      }
      if (left < time) time = left;
    }
    try {
      return await _exchange(payload, method).timeout(time);
    } on TimeoutException {
      throw McpUnavailable('cannot reach $url: timed out');
    } on SocketException catch (error) {
      final cause = switch (error.osError) {
        final cause? => '[Errno ${cause.errorCode}] ${cause.message}',
        null => error.message,
      };
      throw McpUnavailable('cannot reach $url: $cause');
    } on IOException catch (error) {
      throw McpUnavailable('cannot reach $url: $error');
    } on FormatException catch (error) {
      throw McpUnavailable('cannot reach $url: ${error.message}');
    }
  }

  Future<(HttpHeaders, String)> _exchange(
    Map<String, Object?>? payload,
    String method,
  ) async {
    final address = Uri.parse(url);
    if (address.host.isEmpty) throw const FormatException('no host given');
    final request = await _http.openUrl(method, address);
    request.headers
      ..set('Authorization', 'Bearer $_bearer')
      ..set('Content-Type', 'application/json')
      ..set('Accept', 'application/json, text/event-stream');
    if (_session case final session?) {
      request.headers.set('Mcp-Session-Id', session);
    }
    if (payload != null) {
      final body = utf8.encode(jsonEncode(payload));
      request
        ..contentLength = body.length
        ..add(body);
    }
    final reply = await request.close();
    const decoder = Utf8Decoder(allowMalformed: true);
    final body = await reply.transform(decoder).join();
    final code = reply.statusCode;
    if (code >= 200 && code < 300) return (reply.headers, body);
    if (code == 401 || code == 403) {
      throw McpUnavailable('server rejected the token (HTTP $code)');
    }
    throw code >= 500 ? McpUnavailable('HTTP $code') : McpError('HTTP $code');
  }

  Future<Map<String, Object?>> _ask(
    String method,
    Map<String, Object?> params,
  ) async {
    final (headers, body) = await _send({
      'jsonrpc': '2.0',
      'id': ++_last,
      'method': method,
      'params': params,
    });
    if (method == 'initialize') {
      _session = headers['Mcp-Session-Id']?.firstOrNull;
    }
    final message = _message(headers['Content-Type']?.firstOrNull ?? '', body);
    if (message.containsKey('error')) {
      throw McpError(switch (message['error']) {
        {'message': final String said} => said,
        final odd => jsonEncode(odd),
      });
    }
    return switch (message['result']) {
      final Map<String, Object?> result => result,
      null => const {},
      _ => throw McpError(_unreadable(body)),
    };
  }

  /// What [tool] says. Throws a [McpToolError] when it says no.
  Future<String> call(
    String tool, [
    Map<String, String> arguments = const {},
  ]) async {
    if (!_ready) {
      await _ask('initialize', {
        'protocolVersion': '2025-03-26',
        'capabilities': <String, Object?>{},
        'clientInfo': {'name': 'todo-hooks', 'version': '1'},
      });
      await _send({'jsonrpc': '2.0', 'method': 'notifications/initialized'});
      _ready = true;
    }
    final result = await _ask('tools/call', {
      'name': tool,
      'arguments': arguments,
    });
    final text = [
      if (result['content'] case final List<Object?> parts)
        for (final part in parts)
          if (part case {'type': 'text'}) '${part['text'] ?? ''}',
    ].join('\n');
    if (result['isError'] case null || false) return text;
    throw McpToolError(text);
  }

  /// Ends the session, as far as the server listens.
  Future<void> close() async {
    if (_session != null) {
      try {
        await _send(null, method: 'DELETE');
      } on McpError {
        // The server forgets it by itself.
      }
      _session = null;
      _ready = false;
    }
    _http.close(force: true);
  }
}

String _unreadable(String body) =>
    'unparseable response: '
    '${pythonReprOf(String.fromCharCodes(body.runes.take(80)))}';

Map<String, Object?> _message(String type, String body) {
  final candidates = type.contains('text/event-stream')
      ? [
          for (final line in pythonSplitLines(body))
            if (line.startsWith('data:')) pythonStrip(line.substring(5)),
        ]
      : [body];
  for (final candidate in candidates) {
    try {
      final message = pythonJsonDecode(candidate);
      if (message is Map<String, Object?>) return message;
    } on FormatException {
      continue;
    }
  }
  throw McpError(_unreadable(body));
}

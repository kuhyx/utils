import 'dart:async';
import 'dart:convert';

import 'package:flutter_web_drive/src/driver.dart';
import 'package:flutter_web_drive/src/errors.dart';
import 'package:flutter_web_drive/src/tools.dart';
import 'package:python_compat/python_compat.dart';

const List<String> _versions = [
  '2024-11-05',
  '2025-03-26',
  '2025-06-18',
  '2025-11-25',
];

const String _instructions =
    'Drive a Flutter web app in a private headless chromium (never the '
    "user's screen). start once, then tree -> tap/text/key/scroll -> wait -> "
    'shot. Widgets are addressed by their semantics label as shown by `tree`. '
    '`app` namespaces state per app.';

typedef _Json = Map<String, Object?>;

/// Serves the tools over the Model Context Protocol: a JSON-RPC message per
/// line of [input], an answer per line to [send].
///
/// The tools run one after the other, in the order of the calls: a tap and the
/// text after it must not change places. Everything else is answered at once.
/// It ends after the last answer, when [input] ends.
Future<void> serveMcp(
  Stream<List<int>> input,
  void Function(String line) send, {
  Driver Function(String app) driverOf = Driver.new,
}) async {
  final cancelled = <Object?>{};
  var calls = Future<void>.value();
  void answer(Object? id, _Json body) =>
      send(jsonEncode({'jsonrpc': '2.0', 'id': id, ...body}));

  void take(Object? message) {
    if (message is! _Json) {
      return answer(null, _error(-32600, 'Invalid Request'));
    }
    final method = message['method'];
    final params = message['params'];
    final given = params is _Json ? params : const <String, Object?>{};
    final id = message['id'];
    if (method == 'notifications/cancelled') {
      cancelled.add(given['requestId']);
      return;
    }
    // A notification, or an answer: this server never asks.
    if (id == null || method is! String) return;
    switch (method) {
      case 'initialize':
        final wanted = given['protocolVersion'];
        answer(id, {
          'result': {
            'protocolVersion': _versions.contains(wanted)
                ? wanted
                : _versions.last,
            'capabilities': {
              'prompts': {'listChanged': false},
              'resources': {'listChanged': false, 'subscribe': false},
              'tools': {'listChanged': false},
            },
            'serverInfo': {'name': 'flutter-web-drive', 'version': ''},
            'instructions': _instructions,
          },
        });
      case 'ping':
        answer(id, {'result': <String, Object?>{}});
      case 'tools/list':
        answer(id, {
          'result': {
            'tools': [for (final tool in tools) tool.listing],
          },
        });
      case 'resources/list':
        answer(id, {
          'result': {'resources': <Object>[]},
        });
      case 'resources/templates/list':
        answer(id, {
          'result': {'resourceTemplates': <Object>[]},
        });
      case 'prompts/list':
        answer(id, {
          'result': {'prompts': <Object>[]},
        });
      case 'tools/call':
        calls = calls.then((_) async {
          if (cancelled.remove(id)) return;
          answer(id, {'result': await _call(given, driverOf)});
        });
      default:
        answer(id, _error(-32601, 'Method not found', method));
    }
  }

  final lines = input
      .transform(const Utf8Decoder(allowMalformed: true))
      .transform(const LineSplitter());
  await for (final line in lines) {
    if (line.trim().isEmpty) continue;
    final Object? message;
    try {
      message = jsonDecode(line);
    } on FormatException {
      answer(null, _error(-32700, 'Parse error'));
      continue;
    }
    take(message);
  }
  await calls;
}

_Json _error(int code, String message, [Object? data]) => {
  'error': {'code': code, 'message': message, 'data': ?data},
};

/// Runs one tool. What fails in it is an answer for the agent, not an error of
/// the protocol.
Future<_Json> _call(_Json params, Driver Function(String app) driverOf) async {
  _Json text(String text, {required bool isError}) => {
    'content': [
      {'type': 'text', 'text': text},
    ],
    'isError': isError,
  };
  final name = params['name'];
  final tool = tools.where((tool) => tool.name == name).firstOrNull;
  if (tool == null) return text('Unknown tool: $name', isError: true);
  String failed(Object why) => 'Error executing tool $name: $why';
  final arguments = params['arguments'];
  final (:given, :wrong) = tool.check(
    arguments is _Json ? arguments : const {},
  );
  if (wrong.isNotEmpty) {
    final errors = wrong.length == 1 ? 'error' : 'errors';
    return text(
      failed(
        '${wrong.length} validation $errors for ${name}Arguments\n'
        '${wrong.join('\n')}',
      ),
      isError: true,
    );
  }
  try {
    final result = await tool.run(driverOf(given['app']! as String), given);
    return {
      ...text(result, isError: false),
      'structuredContent': {'result': result},
    };
  } on DriveError catch (error) {
    return text(failed(error), isError: true);
  } on Object catch (error) {
    // One broken call must not end the server.
    return text(failed(pythonStrip('$error')), isError: true);
  }
}

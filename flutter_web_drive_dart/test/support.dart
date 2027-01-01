/// What the tests of this package share: a browser that only pretends.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_web_drive/src/page_js.dart';

typedef Json = Map<String, Object?>;

/// A node as the page tells it.
Json node(
  int id, {
  String label = '',
  String tag = 'flt-semantics',
  String role = '',
  Object value = '',
  List<num> at = const [0, 0, 10, 10],
  bool tappable = false,
  List<String> flags = const [],
}) => {
  'id': id,
  'tag': tag,
  'role': role,
  'label': label,
  'value': value,
  'x': at[0],
  'y': at[1],
  'w': at[2],
  'h': at[3],
  'tappable': tappable,
  'flags': flags,
};

/// Compiles the program of this package to [path].
Future<void> compileTo(String path) async {
  final made = await Process.run('dart', [
    ...['compile', 'exe', 'bin/flutter_web_drive.dart', '-o', path],
  ]);
  if (made.exitCode != 0) throw StateError('${made.stdout}${made.stderr}');
}

/// A DevTools port on loopback that writes down what it is asked.
class FakeBrowser {
  FakeBrowser._(this._server) {
    _server.listen((request) => unawaited(_serve(request)));
  }

  static Future<FakeBrowser> start() async =>
      FakeBrowser._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;

  int get port => _server.port;

  /// Every command, `Runtime.evaluate` with its expression.
  final List<Json> asked = [];

  /// The answer of `/json/version`; text is sent as it is.
  Object version = {'User-Agent': 'Mozilla/5.0 HeadlessChrome/155.0'};

  /// The status of every HTTP answer.
  int status = 200;

  /// More targets before the page of the app.
  List<Json> targets = [];

  /// Whether the page of the app is there.
  bool hasPage = true;

  Object? nodes = <Json>[];

  /// What an expression gives: a whole `Runtime.evaluate` result.
  Map<String, Json> values = {};

  /// Methods that the browser refuses, with its words.
  Map<String, String> refused = {};

  /// A method at which the connection ends.
  String? lostAt;

  /// What it tells when a domain is enabled.
  Map<String, List<Json>> events = {};

  Json stats = {'w': 1400, 'h': 879, 'colours': 812, 'stddev': 41.25};

  Json _result(String expression) {
    if (values[expression] case final Json result) return result;
    final Object? value;
    if (expression == enableJs) {
      value = 'on';
    } else if (expression == collectJs) {
      value = nodes;
    } else if (expression == flutterReadyJs || expression == focusJs) {
      value = true;
    } else if (expression == viewportJs) {
      value = [1400, 879];
    } else if (expression.startsWith(imageStatsFn)) {
      value = stats;
    } else {
      value = 'about:blank';
    }
    return {
      'result': {'value': value},
    };
  }

  Future<void> _serve(HttpRequest request) async {
    if (request.uri.path == '/page') {
      final socket = await WebSocketTransformer.upgrade(request);
      await for (final line in socket) {
        final command = jsonDecode('$line') as Json;
        final method = command['method']! as String;
        final params = command['params']! as Json;
        asked.add({'method': method, 'params': params});
        if (method == lostAt) {
          await socket.close();
          return;
        }
        for (final event in events[method] ?? const <Json>[]) {
          socket.add(jsonEncode(event));
        }
        socket.add(
          jsonEncode({
            'id': command['id'],
            if (refused[method] case final String why)
              'error': {'code': -32000, 'message': why}
            else
              'result': switch (method) {
                'Runtime.evaluate' => _result(params['expression']! as String),
                'Page.captureScreenshot' => {
                  'data': base64Encode(utf8.encode('a picture')),
                },
                _ => <String, Object?>{},
              },
          }),
        );
      }
      return;
    }
    final answer = request.uri.path == '/json/version'
        ? version
        : [
            ...targets,
            if (hasPage)
              {
                'type': 'page',
                'url': 'http://app',
                'webSocketDebuggerUrl': 'ws://127.0.0.1:$port/page',
              },
          ];
    request.response
      ..statusCode = status
      ..write(answer is String ? answer : jsonEncode(answer));
    await request.response.close();
  }

  Future<void> stop() => _server.close(force: true);
}

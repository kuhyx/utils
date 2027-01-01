/// For tests of a worker: a Firebase RTDB on a real local port. REST with
/// ETags, server time and
/// `text/event-stream`. The stored tree is what RTDB would hold.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:rtdb_relay_dart/rtdb_relay_pc.dart';

/// The sign-in token that the database takes.
const token = 'secret-token';

/// The database; it starts with an empty tree.
class LiveRtdb {
  new _(this._server) {
    _server.listen((request) => unawaited(_serve(request)));
  }

  /// Starts it on a free port.
  static Future<LiveRtdb> start() async =>
      LiveRtdb._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;
  final List<({String path, HttpResponse out})> _listeners = [];

  /// The whole tree.
  Object? root;

  /// What `{'.sv': 'timestamp'}` becomes.
  int serverTime = 1800000000000;

  /// `METHOD path` of each request.
  final List<String> log = [];

  /// These requests lose their connection without an answer.
  final Set<String> broken = {};

  /// Runs once, just before the request is served.
  final Map<String, void Function()> before = {};

  /// Where it listens.
  String get url => 'http://127.0.0.1:${_server.port}';

  /// How many streams are open.
  int get listeners => _listeners.length;

  /// A client that fails at once; it seals with [sealer].
  RtdbClient client(RelayLayout layout, {RelaySealer? sealer}) => RtdbClient(
    layout: layout,
    databaseUrl: url,
    idToken: () async => token,
    httpClient: relayHttpClient(),
    namespace: '',
    sealer: sealer,
    retryWaits: const [],
  );

  /// The value at [path].
  Object? at(String path) => getAt(root, path);

  /// Writes [value] and tells the streams.
  void write(String path, Object? value) {
    final resolved = _resolve(value);
    root = setAt(root, path, resolved);
    for (final listener in _listeners) {
      if (path == listener.path || path.startsWith('${listener.path}/')) {
        final rel = path.substring(listener.path.length);
        _event(listener.out, 'put', {
          'path': rel.isEmpty ? '/' : rel,
          'data': resolved,
        });
      } else if (listener.path.startsWith('$path/')) {
        _event(listener.out, 'put', {'path': '/', 'data': at(listener.path)});
      }
    }
  }

  /// Sends a bare event, such as `cancel`, to every listener.
  void send(String event) {
    for (final listener in _listeners) {
      _event(listener.out, event, null);
    }
  }

  /// Ends every connection.
  Future<void> close() => _server.close(force: true);

  /// No flush: the answer has no buffer, and a write during one throws.
  void _event(HttpResponse out, String event, Object? data) =>
      out.write('event: $event\ndata: ${jsonEncode(data)}\n\n');

  Object? _resolve(Object? v) => switch (v) {
    {'.sv': 'timestamp'} => serverTime,
    final Map<String, dynamic> m => {
      for (final e in m.entries) e.key: _resolve(e.value),
    },
    _ => v,
  };

  String _etag(Object? value) =>
      value == null ? kNullEtag : base64.encode(utf8.encode(jsonEncode(value)));

  Future<void> _serve(HttpRequest request) async {
    final path = request.uri.path
        .replaceFirst(RegExp(r'\.json$'), '')
        .substring(1);
    final what = '${request.method} $path';
    final body = await utf8.decodeStream(request);
    log.add(what);
    before.remove(what)?.call();
    final out = request.response;
    if (broken.contains(what)) {
      (await out.detachSocket(writeHeaders: false)).destroy();
      return;
    }
    if (request.uri.queryParameters['auth'] != token) {
      out.statusCode = 401;
      await out.close();
      return;
    }
    if (request.headers.value('accept') == 'text/event-stream') {
      out
        ..bufferOutput = false
        ..headers.set('content-type', 'text/event-stream');
      _event(out, 'put', {'path': '/', 'data': at(path)});
      final listener = (path: path, out: out);
      _listeners.add(listener);
      unawaited(
        out.done
            .catchError((_) {})
            .whenComplete(() => _listeners.remove(listener)),
      );
      return;
    }
    final match = request.headers.value('if-match');
    var value = at(path);
    if (match != null && match != _etag(value)) {
      out.statusCode = 412;
    } else {
      switch (request.method) {
        case 'PUT':
          write(path, jsonDecode(body));
          value = at(path);
        case 'DELETE':
          write(path, null);
          value = null;
        case _:
          if (request.uri.queryParameters['shallow'] == 'true' &&
              value is Map<String, dynamic>) {
            value = {for (final key in value.keys) key: true};
          }
      }
    }
    if (request.headers.value('x-firebase-etag') == 'true') {
      out.headers.set('etag', _etag(at(path)));
    }
    out.write(jsonEncode(value));
    await out.close();
  }
}

/// Waits until [test] holds, and fails after 10 s.
Future<void> eventually(FutureOr<bool> Function() test) async {
  final limit = DateTime.now().add(const Duration(seconds: 10));
  while (!await test()) {
    if (DateTime.now().isAfter(limit)) throw TimeoutException('eventually');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

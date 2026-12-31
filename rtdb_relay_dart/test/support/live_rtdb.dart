/// A Firebase RTDB on a real local port: REST with ETags, server time and
/// `text/event-stream`. The stored tree is what RTDB would hold.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:rtdb_relay_dart/rtdb_relay_pc.dart';

import 'e2e_fixture.dart';
import 'tutor_layout.dart';

const token = 'secret-token';

class LiveRtdb {
  new _(this._server) {
    _server.listen((request) => unawaited(_serve(request)));
  }

  static Future<LiveRtdb> start() async =>
      LiveRtdb._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;
  final List<({String path, HttpResponse out})> _listeners = [];

  Object? root;
  int serverTime = 1800000000000;

  /// `METHOD path` of each request.
  final List<String> log = [];

  /// These requests lose their connection without an answer.
  final Set<String> broken = {};

  /// Runs once, just before the request is served.
  final Map<String, void Function()> before = {};

  String get url => 'http://127.0.0.1:${_server.port}';
  int get listeners => _listeners.length;

  RtdbClient client({RelayLayout? layout, bool sealed = true}) => RtdbClient(
    layout: layout ?? tutorLayout,
    databaseUrl: url,
    idToken: () async => token,
    httpClient: relayHttpClient(),
    namespace: '',
    sealer: sealed ? vectorSealer() : null,
    retryWaits: const [],
  );

  Object? at(String path) => getAt(root, path);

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

  Future<void> close() => _server.close(force: true);

  void _event(HttpResponse out, String event, Object? data) {
    out.write('event: $event\ndata: ${jsonEncode(data)}\n\n');
    unawaited(out.flush().catchError((_) {}));
  }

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

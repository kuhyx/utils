import 'dart:convert';
import 'dart:io';

typedef Seen = ({
  String method,
  String path,
  Map<String, String> query,
  HttpHeaders headers,
  String body,
});

/// The server on the PC behind the bridge; answers [reply] and keeps what
/// it saw.
class LoopbackServer {
  new _(this._server) {
    _server.listen((request) async {
      final body = await utf8.decodeStream(request);
      seen.add((
        method: request.method,
        path: request.uri.path,
        query: request.uri.queryParameters,
        headers: request.headers,
        body: body,
      ));
      await reply(request.response);
    });
  }

  static Future<LoopbackServer> start([int port = 0]) async => LoopbackServer._(
    await HttpServer.bind(InternetAddress.loopbackIPv4, port),
  );

  final HttpServer _server;
  final List<Seen> seen = [];

  Future<void> Function(HttpResponse out) reply = (out) async {
    out
      ..headers.set('content-type', 'application/json')
      ..write('{"ok":1}');
    await out.close();
  };

  String get base => 'http://127.0.0.1:${_server.port}';
  Future<void> close() => _server.close(force: true);
}

/// A port that nothing listens on.
Future<int> freePort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

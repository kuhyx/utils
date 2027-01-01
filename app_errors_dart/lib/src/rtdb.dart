import 'dart:convert';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:crdt_sync/crdt_sync_io.dart';
import 'package:http/http.dart' as http;
import 'package:python_compat/python_compat.dart';

/// The credentials read by default: those of the backup timer, which reads the
/// same database.
const String defaultSession = 'firebase_backup';

/// A request failed, or there is no session.
///
/// The [message] never holds the URL: the sign-in token is in it.
class RtdbException implements Exception {
  /// A failure that [message] describes.
  const RtdbException(this.message);

  /// What failed.
  final String message;

  @override
  String toString() => message;
}

/// The Firebase Realtime Database over REST.
class Rtdb {
  /// Talks to [databaseUrl] with the tokens of `idToken`.
  Rtdb(String databaseUrl, {required this._idToken, required this._client})
    : _url = databaseUrl.replaceFirst(RegExp(r'/+$'), '');

  final String _url;
  final Future<String> Function() _idToken;
  final http.Client _client;

  /// Signs in with the stored [session]; an [RtdbException] without one.
  static Future<Rtdb> open({String session = defaultSession}) async {
    final FirebaseConfig config;
    try {
      config = await loadFirebaseConfig();
    } on Exception catch (error) {
      throw RtdbException('no Firebase config (${error.runtimeType})');
    }
    final client = syncHttpClient();
    final auth = FirebaseTokenProvider(
      apiKey: config.apiKey,
      store: credentialStoreFor(session),
      httpClient: client,
    );
    if (!await auth.hasSession()) {
      client.close();
      throw RtdbException(
        "no seeded sign-in session '$session'; seed one with crdt-sync's "
        'tool.seed_session --app $session',
      );
    }
    return Rtdb(config.databaseUrl, idToken: auth.idToken, client: client);
  }

  /// The JSON at [path], null if there is none; only its keys if [shallow].
  Future<Object?> get(String path, {bool shallow = false}) =>
      _send('GET', path, query: shallow ? '&shallow=true' : '');

  /// Writes many paths below [path] at once; null deletes one.
  Future<void> patch(String path, Map<String, Object?> changes) =>
      _send('PATCH', path, body: pythonJsonEncode(changes));

  /// Ends the connections.
  void close() => _client.close();

  Future<Object?> _send(
    String method,
    String path, {
    String query = '',
    String body = '',
  }) async {
    final what = 'RTDB $method $path';
    final String token;
    try {
      token = await _idToken();
    } on Exception catch (error) {
      throw RtdbException('$what: token refresh failed (${error.runtimeType})');
    }
    try {
      final request = http.Request(
        method,
        Uri.parse('$_url/$path.json?auth=$token$query'),
      )..headers['Content-Type'] = 'application/json';
      if (body.isNotEmpty) request.bodyBytes = utf8.encode(body);
      final answer = await http.Response.fromStream(
        await _client.send(request),
      );
      if (answer.statusCode < 200 || answer.statusCode > 299) {
        throw RtdbException('$what: HTTP ${answer.statusCode}');
      }
      return answer.bodyBytes.isEmpty
          ? null
          : pythonJsonDecodeBytes(answer.bodyBytes);
    } on RtdbException {
      rethrow;
    } on Exception catch (error) {
      throw RtdbException('$what: ${error.runtimeType}');
    }
  }
}

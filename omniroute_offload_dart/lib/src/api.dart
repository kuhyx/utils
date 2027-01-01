import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:omniroute_offload/src/gateway.dart';
import 'package:python_compat/python_compat.dart';

/// The chain of free models that the gateway routes over.
const String comboName = 'free-best';

/// Hedge a member of the combo that has not answered: after 15 s OmniRoute
/// starts the next one too and keeps whichever answers first.
///
/// Without it a member that hangs holds the request for its 110 s fetch timeout
/// twice, before the 2 s answer of the next one: the board's pi turns sat quiet
/// that long (todoImplementer stall-model, 2026-12-07). 15 s is past the first
/// member's p95 (5.6 s; p50 1.4 s, p99 19.8 s over 25,744 answers), so 1 to 2
/// calls in 100 are hedged.
const Map<String, Object?> hedging = {
  'zeroLatencyOptimizationsEnabled': true,
  'hedging': true,
  'hedgeDelayMs': 15000,
};

/// The gateway, or another server, answered with an error or not at all.
class ApiException implements Exception {
  /// Says [why].
  const ApiException(this.why);

  /// What went wrong.
  final String why;

  @override
  String toString() => why;
}

/// An answer with no text: the model used all its tokens to think. The login
/// of its provider works.
class EmptyAnswer extends ApiException {
  /// The one reason.
  const EmptyAnswer() : super('empty completion');
}

/// Sends [body] as JSON, by POST if [method] is not given, and returns the
/// JSON answer. [cookies] are sent along and take what the server sets.
Future<Object?> call(
  String url, {
  Object? body,
  String? method,
  Map<String, String> headers = const {},
  Map<String, String>? cookies,
  Duration limit = const Duration(seconds: 15),
}) async {
  final client = HttpClient()..connectionTimeout = limit;
  try {
    final bytes = await _exchange(client, url, body, method, {
      ...headers,
      if (cookies != null && cookies.isNotEmpty)
        'cookie': [
          for (final MapEntry(:key, :value) in cookies.entries) '$key=$value',
        ].join('; '),
    }, cookies).timeout(limit);
    return bytes.isEmpty ? const <String, Object?>{} : _decoded(url, bytes);
  } on ApiException {
    rethrow;
  } on TimeoutException {
    throw ApiException('$url: no answer in ${limit.inSeconds} s');
  } on Exception catch (error) {
    throw Unreachable(url, _reasonOf(error));
  } finally {
    client.close(force: true);
  }
}

Object? _decoded(String url, List<int> bytes) {
  try {
    return pythonJsonDecodeBytes(bytes);
  } on FormatException {
    throw ApiException('$url: not JSON');
  }
}

Future<List<int>> _exchange(
  HttpClient client,
  String url,
  Object? body,
  String? method,
  Map<String, String> headers,
  Map<String, String>? cookies,
) async {
  final request = await client.openUrl(
    method ?? (body == null ? 'GET' : 'POST'),
    Uri.parse(url),
  );
  request.headers.set('content-type', 'application/json');
  headers.forEach(request.headers.set);
  if (body != null) {
    final bytes = utf8.encode(pythonJsonEncode(body));
    request
      ..contentLength = bytes.length
      ..add(bytes);
  }
  final response = await request.close();
  final answer = [for (final part in await response.toList()) ...part];
  if (response.statusCode ~/ 100 != 2) {
    throw HttpFailure(
      url,
      response.statusCode,
      response.reasonPhrase,
      utf8.decode(answer, allowMalformed: true),
    );
  }
  for (final cookie in response.headers['set-cookie'] ?? const <String>[]) {
    final pair = cookie.split(';').first;
    final cut = pair.indexOf('=');
    if (cut > 0) {
      cookies?[pair.substring(0, cut).trim()] = pair.substring(cut + 1).trim();
    }
  }
  return answer;
}

/// An answer with an error code.
class HttpFailure extends ApiException {
  /// The answer [code] with [reason] and [body] from [url].
  HttpFailure(String url, this.code, String reason, this.body)
    : super('$url: HTTP Error $code: $reason');

  /// The HTTP status.
  final int code;

  /// What came with it.
  final String body;
}

/// The server cannot be reached, or the line broke.
class Unreachable extends ApiException {
  /// [url] could not be asked for [reason].
  Unreachable(String url, this.reason) : super('$url: $reason');

  /// What the system said.
  final String reason;
}

String _reasonOf(Object error) => switch (error) {
  SocketException(:final osError?) => osError.message,
  SocketException(:final message) => message,
  HttpException(:final message) => message,
  _ => '$error',
};

/// Whether the gateway answers at all.
Future<bool> isAlive(Gateway gateway) async {
  try {
    await call(
      '${gateway.url}/api/auth/status',
      limit: const Duration(seconds: 5),
    );
    return true;
  } on ApiException {
    return false;
  }
}

/// Asks [model], the combo by default, for one real answer. Throws an
/// [ApiException] if there is none.
Future<void> chat(Gateway gateway, {String model = comboName}) async {
  final reply = await call(
    '${gateway.url}/v1/chat/completions',
    body: {
      'model': model,
      // A reasoning model needs room before its text: kilo-auto/free spent all
      // of 20 on its thoughts (2026-11-29).
      'max_tokens': 300,
      'messages': [
        {'role': 'user', 'content': 'Reply with exactly: OK'},
      ],
    },
    headers: {'authorization': 'Bearer ${gateway.secret('api_key')}'},
    limit: const Duration(seconds: 90),
  );
  if (answerIn(reply) case final text?) {
    if (text.isEmpty) throw const EmptyAnswer();
    return;
  }
  final said = pythonJsonEncode(reply);
  throw ApiException(
    'unexpected reply: ${said.substring(0, said.length.clamp(0, 200))}',
  );
}

/// The text in the chat answer [reply], trimmed; null if it has no place for
/// one.
String? answerIn(Object? reply) => switch (reply) {
  {'choices': [{'message': final Map<String, Object?> message}, ...]} =>
    pythonTruthOf(message['content'])
        ? pythonStrip(pythonStrOf(message['content']))
        : '',
  _ => null,
};

/// A session on the admin API.
class Admin {
  Admin._(this._gateway);

  /// Logs in; throws an [ApiException] if the password is refused.
  static Future<Admin> of(Gateway gateway) async {
    final admin = Admin._(gateway);
    await admin._call(
      '/api/auth/login',
      body: {'password': gateway.secret('admin_password')},
    );
    return admin;
  }

  final Gateway _gateway;
  final Map<String, String> _cookies = {};

  Future<Object?> _call(String path, {Object? body, String? method}) => call(
    '${_gateway.url}$path',
    body: body,
    method: method,
    cookies: _cookies,
  );

  /// The objects of a list that may be wrapped in an object under [key].
  Future<List<Map<String, Object?>>> _list(String path, String key) async {
    final got = await _call(path);
    final list = got is Map<String, Object?> ? got[key] ?? got : got;
    if (list is! List<Object?>) {
      throw ApiException('${_gateway.url}$path: no list of $key');
    }
    return [...list.whereType<Map<String, Object?>>()];
  }

  /// Every connection to a provider.
  Future<List<Map<String, Object?>>> connections() =>
      _list('/api/providers', 'connections');

  /// The input limit of each model that OmniRoute knows one of.
  Future<Map<String, int>> contexts() async => {
    for (final row in await _list('/v1/models', 'data'))
      if ((
            pythonTruthOf(row['max_input_tokens'])
                ? row['max_input_tokens']
                : row['context_length'],
            row['id'],
          )
          case (final int limit, final Object id) when pythonTruthOf(id))
        pythonStrOf(id): limit,
  };

  /// The combo as it is now; null if there is none.
  Future<Combo?> combo() async {
    for (final combo in await _list('/api/combos', 'combos')) {
      if (combo['name'] == comboName) return Combo._(combo);
    }
    return null;
  }

  /// Marks the connection [id] active again; its other fields stay.
  Future<void> reactivate(String id) => _call(
    '/api/providers/$id',
    body: {'testStatus': 'active'},
    method: 'PUT',
  );

  /// Makes the combo route over [models] in this order, with [hedging]. What
  /// else is set in the dashboard stays.
  Future<void> putCombo(List<String> models) async {
    final old = await combo();
    await _call(
      old == null ? '/api/combos' : '/api/combos/${old.id}',
      body: {
        'name': comboName,
        'models': models,
        'strategy': 'priority',
        'config': {...?old?.config, ...hedging},
      },
      method: old == null ? 'POST' : 'PUT',
    );
  }
}

/// A combo of the gateway.
class Combo {
  Combo._(this._fields);

  final Map<String, Object?> _fields;

  Iterable<Map<String, Object?>> get _members => switch (_fields['models']) {
    final List<Object?> members => members.whereType(),
    _ => const [],
  };

  /// Its id.
  String get id => pythonStrOf(_fields['id']);

  /// Its settings.
  Map<String, Object?> get config => switch (_fields['config']) {
    final Map<String, Object?> config => config,
    _ => const {},
  };

  /// Its models, the first choice first.
  List<String> get models => [
    for (final member in _members) pythonStrOf(member['model'] ?? ''),
  ];

  /// The providers it routes to.
  Set<String> get providers => {
    for (final member in _members)
      if (pythonTruthOf(member['providerId']))
        pythonStrOf(member['providerId'])
      else
        providerOf(pythonStrOf(member['model'] ?? '')),
  };
}

/// The provider in the name of a [model].
String providerOf(String model) => model.split('/').first;

/// When the last cooldown of [connection] ends, its own or that of a key.
DateTime? cooldownOf(Map<String, Object?> connection) {
  DateTime? last;
  for (final stamp in [
    connection['rateLimitedUntil'],
    for (final key in keysOf(connection))
      if (key is Map<String, Object?>) key['cooldownUntil'],
  ]) {
    final end = stamp is String ? pythonInstantOf(stamp) : null;
    if (end != null && (last == null || end.isAfter(last))) last = end;
  }
  return last;
}

/// What OmniRoute notes about each key of [connection].
List<Object?> keysOf(Map<String, Object?> connection) =>
    switch (connection['providerSpecificData']) {
      {'apiKeyHealth': final Map<String, Object?> keys} => [...keys.values],
      _ => const [],
    };

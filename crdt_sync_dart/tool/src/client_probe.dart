/// Checks of a stored Desktop OAuth client that need no click.
///
/// Google answers both before any account is involved, so they tell "the
/// console step went wrong" from "Firebase refuses the audience" before the
/// one human click is spent.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'oauth.dart';
import 'tool_env.dart';

typedef ProbeResult = ({bool ok, String detail});

const _redirect = 'http://127.0.0.1:41234';
final _verifier = 'probe-verifier-${'x' * 30}';

/// Judges where the auth endpoint redirects to.
///
/// A good request while signed out redirects too, so the status says nothing:
/// only an `authError` in the target means a refusal.
ProbeResult classifyAuthLocation(String? location) {
  final match = RegExp('authError=([^&]*)').firstMatch(location ?? '');
  if (match == null) {
    return (ok: true, detail: 'auth endpoint accepts the loopback redirect');
  }
  final raw = match[1]!;
  const refused = 'auth endpoint refused the request';
  try {
    final bytes = base64.decode(base64.normalize(Uri.decodeComponent(raw)));
    final text = RegExp(
      '[ -~]{6,}',
    ).allMatches(latin1.decode(bytes)).map((run) => run[0]).join(' | ');
    final short = text.length > 300 ? text.substring(0, 300) : text;
    return (ok: false, detail: '$refused: $short');
  } on FormatException {
    return (ok: false, detail: '$refused (authError=$raw)');
  }
}

/// Judges the answer of the token endpoint to a made-up code.
///
/// `invalid_grant` is the good answer: Google accepted the client and its
/// secret, and only then refused the code.
ProbeResult classifyToken(int status, Map<String, dynamic>? body) {
  if (body == null) {
    return (ok: false, detail: 'token endpoint: HTTP $status, no JSON');
  }
  final description = '${body['error_description'] ?? ''}';
  return switch (body['error']) {
    'invalid_grant' => (
      ok: true,
      detail: 'token endpoint accepts the client and secret',
    ),
    'invalid_client' when description.contains('not found') => (
      ok: false,
      detail:
          'client not found yet: new clients take a few minutes to '
          'propagate; rerun with --verify-only shortly',
    ),
    'invalid_client' => (
      ok: false,
      detail: 'the stored secret is wrong ($description)',
    ),
    _ => (ok: false, detail: 'token endpoint: HTTP $status $body'),
  };
}

Future<ProbeResult> _probeAuth(ToolEnv env, OAuthClient client) async {
  final url = Uri.parse(authEndpoint).replace(
    queryParameters: {
      'client_id': client.id,
      'redirect_uri': _redirect,
      'response_type': 'code',
      'scope': 'openid email',
      'code_challenge': challengeFor(_verifier),
      'code_challenge_method': 'S256',
      'hl': 'en',
    },
  );
  try {
    final reply = await env.client.send(
      http.Request('GET', url)..followRedirects = false,
    );
    await reply.stream.drain<void>();
    return classifyAuthLocation(reply.headers['location']);
  } on http.ClientException catch (error) {
    return (ok: false, detail: 'auth endpoint unreachable: ${error.message}');
  }
}

Future<ProbeResult> _probeToken(ToolEnv env, OAuthClient client) async {
  final http.Response answer;
  try {
    answer = await env.client.post(
      Uri.parse(tokenEndpoint),
      body: {
        'code': 'probe-not-a-real-code',
        'client_id': client.id,
        'client_secret': client.secret,
        'redirect_uri': _redirect,
        'grant_type': 'authorization_code',
        'code_verifier': _verifier,
      },
    );
  } on http.ClientException catch (error) {
    return (ok: false, detail: 'token endpoint unreachable: ${error.message}');
  }
  Object? body;
  try {
    body = jsonDecode(answer.body);
  } on FormatException {
    body = null;
  }
  return classifyToken(
    answer.statusCode,
    body is Map<String, dynamic> ? body : null,
  );
}

/// Runs both checks for [client].
Future<List<ProbeResult>> probeClient(ToolEnv env, OAuthClient client) async =>
    [await _probeAuth(env, client), await _probeToken(env, client)];

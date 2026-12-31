/// The loopback OAuth flow: consent page, one local answer, token exchange.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'tool_env.dart';

const authEndpoint = 'https://accounts.google.com/o/oauth2/v2/auth';
const tokenEndpoint = 'https://oauth2.googleapis.com/token';
const consentTimeout = Duration(seconds: 300);

/// [bytes] random bytes as unpadded base64url.
String randomToken(int bytes) {
  final random = Random.secure();
  return _unpadded([for (var i = 0; i < bytes; i++) random.nextInt(256)]);
}

String _unpadded(List<int> bytes) =>
    base64Url.encode(bytes).replaceAll('=', '');

/// The S256 challenge of [verifier] (RFC 7636).
String challengeFor(String verifier) =>
    _unpadded(sha256.convert(ascii.encode(verifier)).bytes);

/// One OAuth client of this Firebase project.
class OAuthClient {
  const OAuthClient(this.id, this.secret);

  final String id;
  final String secret;
}

/// Waits on [server] for the redirect that carries `code` or `error`.
///
/// Other requests are answered and forgotten: a browser also asks for
/// `/favicon.ico`, and taking that for the answer would end the flow before
/// Google redirects. Returns null after [timeout].
Future<Map<String, String>?> awaitCallback(
  HttpServer server,
  String state, {
  Duration timeout = consentTimeout,
}) async {
  Future<Map<String, String>?> serve() async {
    await for (final request in server) {
      final params = request.uri.queryParameters;
      final response = request.response;
      if (!params.containsKey('code') && !params.containsKey('error')) {
        response.statusCode = HttpStatus.noContent;
        await response.close();
        continue;
      }
      final ok = params.containsKey('code') && params['state'] == state;
      final text = ok
          ? 'Done - you can close this tab.'
          : 'Authorization failed.';
      response
        ..statusCode = ok ? HttpStatus.ok : HttpStatus.badRequest
        ..headers.contentType = ContentType.html
        ..write('<html><body><h2>$text</h2></body></html>');
      await response.close();
      return params;
    }
    return null;
  }

  return serve().timeout(timeout, onTimeout: () => null);
}

String _codeFrom(Map<String, String>? params, String redirect, String state) {
  if (params == null) {
    throw ToolError(
      'no response on $redirect within ${consentTimeout.inSeconds}s',
    );
  }
  if (params.containsKey('error')) {
    throw ToolError('authorization was refused: ${params['error']}');
  }
  if (params['state'] != state) {
    throw ToolError('the callback state did not match; ignoring the response');
  }
  final code = params['code'] ?? '';
  if (code.isEmpty) {
    throw ToolError('the callback carried no authorization code');
  }
  return code;
}

/// Runs the consent flow for [client] and returns the Google ID token.
///
/// With [pkce] it is the flow of a Desktop client, on 127.0.0.1 and any free
/// port. Without it, that of a Web client: Google compares its redirect with
/// the registered one letter by letter, so [port] must be the registered one
/// and the host `localhost`.
Future<String> fetchIdToken(
  ToolEnv env,
  OAuthClient client, {
  int port = 0,
  bool pkce = false,
  String? loginHint,
  bool openBrowser = true,
  Duration timeout = consentTimeout,
}) async {
  final state = randomToken(16);
  final verifier = pkce ? randomToken(64) : null;
  final HttpServer server;
  try {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  } on SocketException catch (error) {
    throw ToolError('port $port cannot be used: ${error.message}');
  }
  final host = pkce ? '127.0.0.1' : 'localhost';
  final redirect = 'http://$host:${server.port}';
  final Map<String, String>? params;
  try {
    final url = Uri.parse(authEndpoint).replace(
      queryParameters: {
        'client_id': client.id,
        'redirect_uri': redirect,
        'response_type': 'code',
        'scope': 'openid email profile',
        'state': state,
        if (verifier != null) ...{
          'code_challenge': challengeFor(verifier),
          'code_challenge_method': 'S256',
        },
        'login_hint': ?loginHint,
        // The picker always shows, so that the right account is a choice.
        'prompt': 'select_account',
      },
    );
    env
      ..say('  ..  open this URL and pick the sync account:')
      ..say('')
      ..say('      $url')
      ..say('');
    // Listens first: the answer may come before the opener returns.
    final answer = awaitCallback(server, state, timeout: timeout);
    if (openBrowser) await env.open('$url');
    params = await answer;
  } finally {
    await server.close(force: true);
  }
  return _exchange(
    env,
    client,
    _codeFrom(params, redirect, state),
    redirect,
    verifier,
  );
}

Future<String> _exchange(
  ToolEnv env,
  OAuthClient client,
  String code,
  String redirect,
  String? verifier,
) async {
  final http.Response response;
  try {
    response = await env.client.post(
      Uri.parse(tokenEndpoint),
      body: {
        'code': code,
        'client_id': client.id,
        'client_secret': client.secret,
        'redirect_uri': redirect,
        'grant_type': 'authorization_code',
        'code_verifier': ?verifier,
      },
    );
  } on http.ClientException catch (error) {
    throw ToolError('network error exchanging the code: ${error.message}');
  }
  if (response.statusCode != 200) {
    throw ToolError(
      'token exchange failed: HTTP ${response.statusCode} ${response.body}',
    );
  }
  final token = (jsonDecode(response.body) as Map<String, dynamic>)['id_token'];
  if (token is! String || token.isEmpty) {
    throw ToolError(
      "the token response carried no id_token; was 'openid' in the scopes?",
    );
  }
  return token;
}

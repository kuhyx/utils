import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

const _retryStatuses = {429, 500, 502, 503, 504};
const _retryDelays = [
  Duration.zero,
  Duration(milliseconds: 600),
  Duration(milliseconds: 1200),
];

/// An HTTP client for headless sync: it gives up on a silent server after
/// [timeout], and repeats a failed GET up to three times.
///
/// Only a GET is repeated. A write whose answer got lost may have landed;
/// sending it again would write over what another device did since.
///
/// Timeouts and TLS failures arrive as [http.ClientException], the one error
/// the transports of this package treat as "no network".
http.Client syncHttpClient({
  Duration timeout = const Duration(seconds: 15),
  http.Client? inner,
  Future<void> Function(Duration delay)? sleep,
}) => _SyncHttpClient(
  inner ?? IOClient(HttpClient()..connectionTimeout = timeout),
  timeout,
  sleep ?? Future<void>.delayed,
);

class _SyncHttpClient extends http.BaseClient {
  _SyncHttpClient(this._inner, this._timeout, this._sleep);

  final http.Client _inner;
  final Duration _timeout;
  final Future<void> Function(Duration delay) _sleep;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.method != 'GET') return _once(request);
    for (final delay in _retryDelays) {
      try {
        final response = await _once(_copy(request));
        if (!_retryStatuses.contains(response.statusCode)) return response;
        await response.stream.drain<void>();
      } on http.ClientException {
        // Tried again below; the last try reports its own error.
      }
      await _sleep(delay);
    }
    return _once(_copy(request));
  }

  /// A request can be sent only once, so each try gets its own.
  http.Request _copy(http.BaseRequest request) =>
      http.Request(request.method, request.url)
        ..headers.addAll(request.headers)
        ..followRedirects = request.followRedirects
        ..maxRedirects = request.maxRedirects
        ..persistentConnection = request.persistentConnection;

  Future<http.StreamedResponse> _once(http.BaseRequest request) async {
    final http.StreamedResponse response;
    try {
      response = await _inner.send(request).timeout(_timeout);
    } on Exception catch (error) {
      throw _asClientException(error, request.url);
    }
    final body = response.stream
        .timeout(_timeout)
        .handleError(
          (Object error) =>
              throw _asClientException(error as Exception, request.url),
          test: (error) => error is Exception,
        );
    return http.StreamedResponse(
      body,
      response.statusCode,
      contentLength: response.contentLength,
      request: response.request,
      headers: response.headers,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

  Exception _asClientException(Exception error, Uri url) => switch (error) {
    TimeoutException() => http.ClientException(
      'no answer in ${_timeout.inSeconds} s',
      url,
    ),
    TlsException(:final message) => http.ClientException(message, url),
    _ => error,
  };

  @override
  void close() => _inner.close();
}

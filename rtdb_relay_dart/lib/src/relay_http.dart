/// The HTTP client of a worker that runs for weeks: no call waits for ever.
library;

import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// How long a connection may take.
const Duration kConnectTimeout = Duration(seconds: 15);

/// How long the server may be silent in a normal call.
const Duration kSilenceTimeout = Duration(seconds: 30);

/// The same for a stream: RTDB sends a keep-alive every 30 s.
const Duration kStreamSilenceTimeout = Duration(seconds: 75);

/// A client that gives up on a silent server and drops the connection.
///
/// Every failure is an [http.ClientException], the one error that the REST
/// client and the stream treat as "no network". It repeats nothing.
http.Client relayHttpClient({
  Duration connect = kConnectTimeout,
  Duration silence = kSilenceTimeout,
  Duration streamSilence = kStreamSilenceTimeout,
}) => _RelayHttpClient(
  IOClient(HttpClient()..connectionTimeout = connect),
  silence,
  streamSilence,
);

class _RelayHttpClient extends http.BaseClient {
  new(this._inner, this._silence, this._streamSilence);

  final http.Client _inner;
  final Duration _silence;
  final Duration _streamSilence;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final url = request.url;
    final limit = request.headers['Accept'] == 'text/event-stream'
        ? _streamSilence
        : _silence;
    final silent = http.ClientException(
      'no answer in ${limit.inSeconds} s',
      url,
    );
    final abort = Completer<void>();
    void giveUp() {
      if (!abort.isCompleted) abort.complete();
    }

    if (request case http.Abortable(:final abortTrigger?)) {
      unawaited(abortTrigger.whenComplete(giveUp));
    }
    // The caller's request has no way to be aborted from here; a copy has.
    final body = await request.finalize().toBytes();
    final copy =
        http.AbortableRequest(request.method, url, abortTrigger: abort.future)
          ..headers.addAll(request.headers)
          ..followRedirects = request.followRedirects
          ..maxRedirects = request.maxRedirects
          ..persistentConnection = request.persistentConnection
          ..bodyBytes = body;

    final http.StreamedResponse response;
    try {
      response = await _inner
          .send(copy)
          .timeout(
            limit,
            onTimeout: () {
              giveUp();
              throw silent;
            },
          );
    } on Exception catch (error) {
      throw _asClientException(error, url);
    }
    final stream = response.stream
        .timeout(
          limit,
          onTimeout: (sink) {
            sink
              ..addError(silent)
              ..close();
            giveUp();
          },
        )
        .handleError(
          (Object error) => throw _asClientException(error as Exception, url),
          test: (error) => error is Exception,
        );
    return http.StreamedResponse(
      stream,
      response.statusCode,
      contentLength: response.contentLength,
      request: request,
      headers: response.headers,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

  @override
  void close() => _inner.close();
}

http.ClientException _asClientException(Exception error, Uri url) =>
    switch (error) {
      http.ClientException() => error,
      TlsException(:final message) ||
      SocketException(:final message) ||
      HttpException(:final message) => http.ClientException(message, url),
      _ => http.ClientException('${error.runtimeType}', url),
    };

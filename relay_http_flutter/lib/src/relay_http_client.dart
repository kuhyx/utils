/// An [http.Client] whose requests go to the PC through the sealed relay.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:rtdb_relay/rtdb_relay.dart';

/// The nodes under [base], as `rtdb_relay.http_bridge` on the PC has them.
RelayLayout relayHttpLayout(String base) =>
    RelayLayout(base, clear: kRelayClear, units: kRelayUnits);

const _letters = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

/// An id for a request made at [now]; the PC wants a ULID.
String ulid(DateTime now, {Random? random}) {
  final source = random ?? Random.secure();
  var left = now.millisecondsSinceEpoch;
  final time = List.filled(10, '0');
  for (var i = 9; i >= 0; i--) {
    time[i] = _letters[left % 32];
    left ~/= 32;
  }
  return [
    ...time,
    for (var i = 0; i < 16; i++) _letters[source.nextInt(32)],
  ].join();
}

/// The PC gave no answer, or refused; [message] is for the owner.
class PcException extends http.ClientException {
  /// Creates it.
  new(String message, {this.mayHaveRun = false, Uri? uri})
    : super(message, uri);

  /// Whether the PC may have done what was asked all the same.
  final bool mayHaveRun;

  @override
  String toString() => message;
}

/// Sends each request as one sealed relay request. Only method, path, query
/// and a text body travel: the host of a URL means nothing here.
class RelayHttpClient extends http.BaseClient {
  /// Creates the client. The tests set [clock] and shorten the waits.
  new({
    required this.client,
    RtdbStream? stream,
    this.clock = DateTime.now,
    this.claimWait = const Duration(seconds: 15),
    this.answerWait = const Duration(seconds: 200),
    this.linger = const Duration(seconds: 30),
  }) : _hub = RequestHub(
         stream ?? RtdbStream(client),
         '${client.layout.root}/requests',
       );

  /// Seals, sends and opens.
  final RtdbClient client;

  /// The time now.
  final DateTime Function() clock;

  /// How long the PC may take to notice a request.
  final Duration claimWait;

  /// How long the PC may work on a request it noticed.
  final Duration answerWait;

  /// How long the connection stays open for a next request.
  final Duration linger;

  /// Whether the PC answered the last request; null before the first.
  final ValueNotifier<bool?> reachable = ValueNotifier(null);

  final RequestHub _hub;
  StreamSubscription<Object?>? _held;
  Timer? _letGo;

  void _hold(String rid) {
    // One open connection covers this request and all later ones.
    _held ??= _hub.watch(rid).listen((_) {});
    _letGo?.cancel();
    _letGo = Timer(linger, _release);
  }

  void _release() {
    unawaited(_held?.cancel());
    _held = null;
  }

  @override
  void close() {
    _letGo?.cancel();
    _release();
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final text = utf8.decode(await request.finalize().toBytes());
    final now = clock();
    final rid = ulid(now);
    final node = '${client.layout.root}/requests/$rid';
    final claimed = Completer<void>();
    final answered = Completer<Object?>();
    _hold(rid);
    final sub = _hub.watch(rid).listen((value) {
      final result = getAt(value, 'result');
      final taken = result != null || getAt(value, 'claim') != null;
      if (taken && !claimed.isCompleted) claimed.complete();
      if (result != null && !answered.isCompleted) answered.complete(result);
    });
    try {
      await client.put('$node/req', {
        'kind': 'http',
        'dev': 'phone',
        'created': {'.sv': 'timestamp'},
        'sent_at': now.millisecondsSinceEpoch,
        'body': {
          'method': request.method,
          'path': request.url.path,
          'query': request.url.queryParameters,
          if (text.isNotEmpty) 'body': text,
          'sent_at': now.millisecondsSinceEpoch,
        },
      });
      await claimed.future.timeout(claimWait);
      final result = await answered.future.timeout(answerWait);
      reachable.value = true;
      return _response(request, result);
    } on PcException {
      rethrow;
    } on TimeoutException {
      reachable.value = false;
      throw PcException(
        claimed.isCompleted
            ? 'The PC took too long. Look first, before you try again.'
            : 'The PC does not answer. It may be off.',
        mayHaveRun: claimed.isCompleted,
        uri: request.url,
      );
    } on Exception catch (error) {
      reachable.value = false;
      throw PcException(
        'No connection to the PC.',
        mayHaveRun: error is! RtdbError || !error.isAuth,
        uri: request.url,
      );
    } finally {
      unawaited(sub.cancel());
      // Taken back, or read: either way it must not lie there. The PC
      // refuses one that stays once it is two minutes old.
      client.delete(node).ignore();
    }
  }

  http.StreamedResponse _response(http.BaseRequest request, Object? result) {
    if (result case {
      'ok': true,
      'status': final int status,
      'type': final String type,
      'gz': final String packed,
    }) {
      final bytes = gzip.decode(base64Decode(packed));
      return http.StreamedResponse(
        Stream.value(bytes),
        status,
        contentLength: bytes.length,
        headers: {if (type.isNotEmpty) 'content-type': type},
        request: request,
      );
    }
    throw PcException(
      switch (result) {
        {'error': final String why} => 'The PC says: $why.',
        _ => 'The PC gave an answer this app does not know.',
      },
      mayHaveRun: result is! Map || result['code'] == 'broken',
      uri: request.url,
    );
  }
}

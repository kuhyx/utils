/// Serves `requests/{rid}` with one handler per kind (the PC side).
///
/// A client writes `requests/{rid}/req` = `{"kind", "dev", "created",
/// "sent_at", "body"}` (sealed). The server claims it ([Lease]), runs the
/// handler for `kind` and writes `requests/{rid}/result` = `{"ok": true,
/// "kind", "at", ...data}` or `{"ok": false, "kind", "code", "error",
/// "retry", "at"}`. It fails closed:
///
/// - only kinds with a handler run; any other kind gets `unknown_kind`;
/// - an unsealed (plaintext) or unreadable `req` gets `unsealed`;
/// - a request id that is not a ULID is never used in a path (skipped);
/// - a bug in a handler becomes an `internal` result, never silence.
library;

import 'dart:async';

import 'package:rtdb_relay_dart/src/json_tree.dart';
import 'package:rtdb_relay_dart/src/layout.dart';
import 'package:rtdb_relay_dart/src/lease.dart';
import 'package:rtdb_relay_dart/src/relay_log.dart';
import 'package:rtdb_relay_dart/src/rtdb_client.dart';
import 'package:rtdb_relay_dart/src/rtdb_event.dart';
import 'package:rtdb_relay_dart/src/rtdb_stream.dart';

/// Answers one request body with the data of its result.
typedef RequestHandler = Future<Map<String, Object?>> Function(
  Map<String, Object?> body,
);

/// A handler's refusal: [code] and [message] reach the client.
class RequestError implements Exception {
  /// Fails the request with [code]; [retry] tells the client it may retry.
  const new(this.code, this.message, {this.retry = false});

  /// A short name that the client can test for.
  final String code;

  /// The reason, for a person.
  final String message;

  /// Whether the same request can succeed later.
  final bool retry;

  @override
  String toString() => 'RequestError($code): $message';
}

Map<String, Object?> _failure(
  Object? kind,
  String code,
  String message, {
  bool retry = false,
}) => {
  'ok': false,
  'kind': kind is String ? kind : '',
  'code': code,
  'error': message,
  'retry': retry,
  'at': kServerTime,
};

/// Claims and answers requests under the root of a sealed client.
class RequestServer {
  /// Serves with [db] (the sealed client); [worker] names this process.
  new(
    this.db,
    this.worker,
    this.handlers, {
    DateTime Function()? clock,
    this.log = logToStderr,
    this.renewEvery = kRenew,
    Sleep? sleep,
  }) : _clock = clock ?? DateTime.now,
       _stream = RtdbStream(db.raw(), sleep: sleep);

  /// The sealed client.
  final RtdbClient db;

  /// The name in each claim.
  final String worker;

  /// What runs, by kind.
  final Map<String, RequestHandler> handlers;

  /// Where a failure is reported.
  final RelayLog log;

  /// How often a running request renews its claim.
  final Duration renewEvery;

  final DateTime Function() _clock;

  /// Raw, so that the server sees whether a request was sealed.
  final RtdbStream _stream;

  final Map<String, Future<void>> _running = {};

  /// Finished results that the tree does not show yet; true once written.
  ///
  /// The claim of this worker is claimable by itself, so without this list an
  /// event that arrives before the result does would run the request again.
  final Map<String, ({Map<String, Object?> result, bool written})> _finished =
      {};

  StreamSubscription<RtdbEvent>? _events;
  Completer<void>? _done;

  /// The requests that run now.
  Iterable<Future<void>> get running => _running.values.toList();

  String _path(String rid) => '${db.layout.root}/requests/$rid';

  /// The opened `req`, or null when it was not sealed, or not with this key.
  Future<Map<String, Object?>?> _requestOf(String rid, Object? raw) async {
    if (raw is! Map || raw[kSealedKey] is! String) return null;
    final req = await db.opened('${_path(rid)}/req', raw);
    return req is Map<String, Object?> && !req.containsKey(kSealedKey)
        ? req
        : null;
  }

  /// Serves one pending request [node]; null when it is not ours to answer.
  Future<Map<String, Object?>?> answer(
    String rid,
    Map<String, Object?> node,
  ) async {
    if (!isValidRid(rid) ||
        node.containsKey('result') ||
        !node.containsKey('req')) {
      return null;
    }
    final req = await _requestOf(rid, node['req']);
    final kind = req?['kind'];
    final lease = Lease(db, rid, worker, clock: _clock, log: log);
    if (!await lease.take()) return null;
    final Map<String, Object?> result;
    if (req == null) {
      result = _failure(kind, 'unsealed', 'request was not sealed');
    } else if (handlers[kind] case final handler?) {
      result = resultFor(
        rid,
        await _run(lease, kind! as String, handler, bodyFor(rid, req)),
      );
    } else {
      result = _failure(kind, 'unknown_kind', "no handler for '$kind'");
    }
    _finished[rid] = (result: result, written: false);
    await _write(rid);
    return result;
  }

  Future<void> _write(String rid) async {
    final result = _finished[rid]!.result;
    await db.put('${_path(rid)}/result', result);
    _finished[rid] = (result: result, written: true);
    await onWritten(rid, result);
  }

  /// What the handler gets of [req], the opened request [rid]. A worker that
  /// needs more than the body, as the time of the request, overrides it.
  Map<String, Object?> bodyFor(String rid, Map<String, Object?> req) =>
      switch (req['body']) {
        final Map<String, Object?> body => body,
        _ => {},
      };

  /// What is written for [rid], from the [result] of its handler.
  Map<String, Object?> resultFor(String rid, Map<String, Object?> result) =>
      result;

  /// Comes after the [result] of [rid] is in the database, also when only a
  /// later try could write it.
  Future<void> onWritten(String rid, Map<String, Object?> result) async {}

  Future<Map<String, Object?>> _run(
    Lease lease,
    String kind,
    RequestHandler handler,
    Map<String, Object?> body,
  ) async {
    var renewing = false;
    final keeper = Timer.periodic(renewEvery, (_) async {
      if (renewing) return;
      renewing = true;
      try {
        await lease.renew('running');
      } on Object catch (error) {
        log('WARNING', 'renewal of ${lease.rid}: ${describeError(error)}');
      } finally {
        renewing = false;
      }
    });
    try {
      final data = await handler(body);
      return {...data, 'ok': true, 'kind': kind, 'at': kServerTime};
    } on RequestError catch (error) {
      return _failure(kind, error.code, error.message, retry: error.retry);
    } on Object catch (error, trace) {
      log('ERROR', 'handler $kind failed: ${describeError(error)}\n$trace');
      return _failure(kind, 'internal', '${error.runtimeType}', retry: true);
    } finally {
      keeper.cancel();
    }
  }

  /// Starts every pending request in [tree] that does not run already.
  void dispatch(Map<String, Object?> tree) {
    _finished.removeWhere((rid, _) {
      final node = tree[rid];
      return !_running.containsKey(rid) &&
          (node is! Map || node.containsKey('result'));
    });
    for (final MapEntry(key: rid, value: node) in tree.entries) {
      if (_running.containsKey(rid) ||
          node is! Map<String, Object?> ||
          node.containsKey('result')) {
        continue;
      }
      final finished = _finished[rid];
      if (finished != null && finished.written) continue;
      _running[rid] = _serve(rid, node, again: finished != null);
    }
  }

  /// With [again] the request has run, but its result could not be written.
  Future<void> _serve(
    String rid,
    Map<String, Object?> node, {
    required bool again,
  }) async {
    // Later than `_running[rid] = `, so that the removal below finds it.
    await null;
    try {
      await (again ? _write(rid) : answer(rid, node));
    } on Object catch (error) {
      log('ERROR', 'request $rid failed: ${describeError(error)}');
    } finally {
      unawaited(_running.remove(rid));
    }
  }

  /// Watches `requests` until [stop]; throws when the rules refuse it.
  Future<void> run() {
    final done = _done = Completer<void>();
    Object? tree;
    _events = _stream
        .listen('${db.layout.root}/requests')
        .listen(
          (event) {
            switch (event) {
              case RtdbPut() || RtdbPatch():
                tree = applyEvent(tree, event);
                if (tree case final Map<String, Object?> nodes) {
                  dispatch(nodes);
                } else {
                  dispatch({});
                }
              case RtdbDisconnected(:final error):
                final why = error == null ? 'it ended' : describeError(error);
                log('WARNING', 'stream requests dropped ($why)');
              case RtdbCancel() when !done.isCompleted:
                done.completeError(
                  const RtdbError('stream requests cancelled by the server'),
                );
              case _:
                break;
            }
          },
          onDone: () {
            if (!done.isCompleted) done.complete();
          },
        );
    return done.future.whenComplete(() => _events?.cancel());
  }

  /// Ends [run]. What runs now goes on; see [running].
  Future<void> stop() async {
    await _events?.cancel();
    final done = _done;
    if (done != null && !done.isCompleted) done.complete();
  }
}

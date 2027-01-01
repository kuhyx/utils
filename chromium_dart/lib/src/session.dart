import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// What the browser said about its page without being asked.
typedef CdpEvent = ({String method, Map<String, Object?> params});

/// A call that the browser refused, or a browser that is gone.
class CdpError implements Exception {
  /// Creates the error; with [lost] there is nobody left to talk to.
  const CdpError(this.message, {this.lost = false});

  /// What went wrong.
  final String message;

  /// Whether the connection is gone, or the browser stopped answering.
  final bool lost;

  @override
  String toString() => message;
}

/// One conversation with a page, or with the browser itself.
class CdpSession {
  CdpSession._(this._socket, this.patience) {
    _socket.listen(
      _take,
      onError: (Object _) => _end(),
      onDone: _end,
      cancelOnError: true,
    );
  }

  /// Opens the conversation at [url], a `webSocketDebuggerUrl`.
  static Future<CdpSession> connect(
    String url, {
    Duration patience = const Duration(seconds: 30),
  }) async {
    try {
      return CdpSession._(
        await WebSocket.connect(url).timeout(patience),
        patience,
      );
    } on Exception catch (error) {
      throw CdpError('cannot connect to $url: $error', lost: true);
    }
  }

  final WebSocket _socket;

  /// How long a call may take.
  final Duration patience;

  final Map<int, Completer<Map<String, Object?>>> _open = {};
  final StreamController<CdpEvent> _events = StreamController.broadcast(
    sync: true,
  );
  int _last = 0;
  bool _ended = false;

  /// All events from now on. Most need `X.enable` first.
  Stream<CdpEvent> get events => _events.stream;

  void _take(Object? data) {
    if (data is! String) return;
    final message = jsonDecode(data) as Map<String, Object?>;
    final id = message['id'];
    if (id is! int) {
      _events.add((
        method: '${message['method']}',
        params: message['params'] as Map<String, Object?>? ?? const {},
      ));
      return;
    }
    final answer = _open.remove(id);
    if (answer == null) return;
    if (message['error'] case final Object error) {
      final why = error is Map ? error['message'] ?? error : error;
      answer.completeError(CdpError('$why'));
    } else {
      answer.complete(message['result'] as Map<String, Object?>? ?? const {});
    }
  }

  void _end() {
    if (_ended) return;
    _ended = true;
    for (final answer in _open.values) {
      answer.completeError(const CdpError('connection lost', lost: true));
    }
    _open.clear();
    unawaited(_events.close());
  }

  /// Gives one command and returns its result.
  Future<Map<String, Object?>> call(
    String method, [
    Map<String, Object?> params = const {},
    Duration? within,
  ]) => _send({'method': method, 'params': params}, within);

  /// The same for a worker of the page. Its [session] id comes with the event
  /// `Target.attachedToTarget` after `Target.setAutoAttach` with `flatten`;
  /// its events are among [events].
  Future<Map<String, Object?>> callIn(
    String session,
    String method, [
    Map<String, Object?> params = const {},
  ]) => _send({'sessionId': session, 'method': method, 'params': params});

  Future<Map<String, Object?>> _send(
    Map<String, Object?> command, [
    Duration? within,
  ]) async {
    final method = command['method'];
    if (_ended) throw CdpError('$method: connection lost', lost: true);
    final id = ++_last;
    final answer = _open[id] = Completer();
    _socket.add(jsonEncode({'id': id, ...command}));
    try {
      return await answer.future.timeout(within ?? patience);
    } on TimeoutException {
      _open.remove(id);
      throw CdpError(
        '$method: no answer in ${(within ?? patience).inSeconds}s',
        lost: true,
      );
    } on CdpError catch (error) {
      throw CdpError('$method: ${error.message}', lost: error.lost);
    }
  }

  /// The value of [expression] in the page; a promise is waited for. What the
  /// page throws is a [CdpError].
  Future<Object?> evaluate(String expression) async {
    final result = await call('Runtime.evaluate', {
      'expression': expression,
      'returnByValue': true,
      'awaitPromise': true,
    });
    if (result['exceptionDetails'] case final Map<String, Object?> thrown) {
      final exception = thrown['exception'];
      final text = exception is Map ? exception['description'] : null;
      throw CdpError('${text ?? thrown['text'] ?? 'exception'}'.split('\n')[0]);
    }
    return (result['result'] as Map<String, Object?>?)?['value'];
  }

  /// Ends the conversation; the page goes on.
  Future<void> close() async {
    await _socket.close().timeout(
      const Duration(seconds: 2),
      onTimeout: () => null,
    );
    _end();
  }
}

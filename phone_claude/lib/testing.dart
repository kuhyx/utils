/// A fake phone for an app's tests.
library;

import 'dart:async';

import 'package:phone_claude/phone_claude.dart';

/// Set `PhoneClaude.instance = FakePhoneClaude()` in a test.
class FakePhoneClaude implements PhoneClaude {
  /// Creates it.
  FakePhoneClaude({
    this.answer = const PhoneAnswer(text: 'fake answer'),
    this.onAsk,
    this.error,
    this.statusValue = const PhoneStatus(),
    this.backendValue = const PhoneBackend(port: 8778, token: 'fake-token'),
  });

  /// What [ask] gives when [onAsk] is null.
  PhoneAnswer answer;

  /// Answers each ask in place of [answer].
  FutureOr<PhoneAnswer> Function(PhoneAsk ask)? onAsk;

  /// When set, every call throws it.
  PhoneClaudeException? error;

  /// What [status] gives.
  PhoneStatus statusValue;

  /// What [backend] gives.
  PhoneBackend backendValue;

  /// Every ask made, oldest first.
  final List<PhoneAsk> asks = [];

  /// Every id cancelled.
  final List<String> cancelled = [];

  /// The ids claude-phone is running. Add one to play a request that an
  /// earlier run of the app sent and that still runs.
  final Set<String> running = {};

  /// What [cancel] gives. False: the withdrawal does not arrive, and the id
  /// stays in [running].
  bool cancelConfirmed = true;

  final _running = <String, Completer<PhoneAnswer>>{};

  @override
  Future<PhoneAnswer> ask(
    PhoneAsk ask, {
    void Function(PhoneState state)? onState,
  }) {
    asks.add(ask);
    final failure = error;
    if (failure != null) return Future.error(failure);
    onState?.call(const PhoneState('thinking'));
    final done = _running[ask.id] = Completer<PhoneAnswer>();
    running.add(ask.id);
    unawaited(
      Future.sync(() => onAsk?.call(ask) ?? answer).then(
        (value) {
          if (done.isCompleted) return;
          running.remove(ask.id);
          done.complete(value);
        },
        onError: (Object failed, StackTrace stack) {
          if (done.isCompleted) return;
          running.remove(ask.id);
          done.completeError(failed, stack);
        },
      ),
    );
    return done.future;
  }

  @override
  Future<bool> cancel(String id) async {
    cancelled.add(id);
    final done = _running.remove(id);
    if (done != null && !done.isCompleted) {
      done.completeError(
        const PhoneClaudeException(PhoneClaudeException.cancelled),
      );
    }
    if (cancelConfirmed) running.remove(id);
    return cancelConfirmed;
  }

  @override
  Future<PhoneStatus> status() async {
    final failure = error;
    if (failure != null) throw failure;
    return statusValue;
  }

  @override
  Future<PhoneBackend> backend(String name) async {
    final failure = error;
    if (failure != null) throw failure;
    return backendValue;
  }
}

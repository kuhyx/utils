/// The client of claude-phone's bound service.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:phone_claude/src/types.dart';

/// Asks claude-phone. Use [instance]; tests swap in a fake.
abstract class PhoneClaude {
  /// The one every app uses.
  static PhoneClaude instance = ChannelPhoneClaude();

  /// Asks, and completes with the answer or a [PhoneClaudeException].
  Future<PhoneAnswer> ask(
    PhoneAsk ask, {
    void Function(PhoneState state)? onState,
  });

  /// Withdraws the request [id], also one an earlier run of this app sent:
  /// claude-phone keeps running it after the app is killed. An [ask] of this
  /// run ends with `cancelled` at once.
  ///
  /// True when the phone no longer runs [id]: claude-phone got the withdrawal,
  /// or there is no claude-phone. False when it could not be handed over, so
  /// the request may still run. Never throws for that.
  Future<bool> cancel(String id);

  /// What the phone can do now.
  Future<PhoneStatus> status();

  /// Starts the server [name] in Debian, or finds it running.
  Future<PhoneBackend> backend(String name);
}

const _ask = 1;
const _cancel = 2;
const _status = 3;
const _backend = 4;
const _state = 10;
const _done = 11;
const _failed = 12;
const _statusReply = 13;

class _Pending {
  _Pending(this.timeout, this.onState);

  final Duration timeout;
  final void Function(PhoneState)? onState;
  final completer = Completer<Map<String, Object?>>();
  Timer? timer;
}

/// [PhoneClaude] over the plugin's method channel.
class ChannelPhoneClaude implements PhoneClaude {
  /// Creates it. The durations are what the client adds to a request's own
  /// timeout, so it never waits for ever.
  ChannelPhoneClaude({
    this.margin = const Duration(seconds: 60),
    this.queueWait = const Duration(minutes: 10),
    this.statusWait = const Duration(seconds: 20),
    this.backendWait = const Duration(seconds: 120),
  });

  /// The channel to the plugin.
  @visibleForTesting
  static const channel = MethodChannel('dev.kuhy.phone_claude');

  /// Added for starting Debian or loading the model.
  final Duration margin;

  /// How long a request may wait behind other apps' requests.
  final Duration queueWait;

  /// How long [status] and [cancel] wait.
  final Duration statusWait;

  /// How long [backend] waits.
  final Duration backendWait;

  final _pending = <String, _Pending>{};
  final _asks = <String, Future<PhoneAnswer>>{};
  bool _listening = false;

  @override
  Future<PhoneAnswer> ask(
    PhoneAsk ask, {
    void Function(PhoneState state)? onState,
  }) => _asks[ask.id] ??= _run(ask, onState).whenComplete(() {
    unawaited(_asks.remove(ask.id));
  });

  Future<PhoneAnswer> _run(
    PhoneAsk ask,
    void Function(PhoneState)? onState,
  ) async {
    final reply = await _send(
      _ask,
      ask.id,
      ask.timeout + margin,
      onState: onState,
      body: ask.toJson(),
      files: [
        for (final file in ask.files)
          {'name': file.name, 'bytes': file.bytes, 'path': file.path},
      ],
    );
    final body = _body(reply);
    return PhoneAnswer(
      engine: _string(body['engine'], 'claude'),
      model: _string(body['model'], ''),
      text: _string(body['text'], ''),
      data: body['data'],
    );
  }

  @override
  Future<bool> cancel(String id) {
    _fail(id, const PhoneClaudeException(PhoneClaudeException.cancelled));
    return _tellCancel(id);
  }

  @override
  Future<PhoneStatus> status() async {
    final body = _body(await _send(_status, phoneUlid(), statusWait));
    final percent = body['local_percent'];
    return PhoneStatus(
      claude: _string(body['claude'], 'not_set_up'),
      online: body['online'] == true,
      local: _string(body['local'], 'absent'),
      localPercent: percent is num ? percent.toInt() : 0,
      localModel: _string(body['local_model'], ''),
    );
  }

  @override
  Future<PhoneBackend> backend(String name) async {
    final body = _body(
      await _send(_backend, phoneUlid(), backendWait, body: {'name': name}),
    );
    final port = body['port'];
    final token = body['token'];
    if (port is! int || token is! String) {
      throw const PhoneClaudeException('model_error', 'bad backend reply');
    }
    return PhoneBackend(port: port, token: token);
  }

  static String _string(Object? value, String other) =>
      value is String ? value : other;

  static Map<String, Object?> _body(Map<String, Object?> reply) {
    try {
      final body = jsonDecode(_string(reply['body'], ''));
      if (body is Map<String, Object?>) return body;
    } on FormatException {
      // Falls through to the exception below.
    }
    throw const PhoneClaudeException('model_error', 'unreadable reply');
  }

  Future<Map<String, Object?>> _send(
    int what,
    String id,
    Duration wait, {
    void Function(PhoneState)? onState,
    Map<String, Object?>? body,
    List<Map<String, Object?>> files = const [],
  }) async {
    if (!_onAndroid) {
      throw const PhoneClaudeException(PhoneClaudeException.notInstalled);
    }
    if (!_listening) {
      channel.setMethodCallHandler(_onReply);
      _listening = true;
    }
    final pending = _Pending(wait, onState);
    _pending[id] = pending;
    _arm(id, pending, wait);
    unawaited(_deliver(what, id, pending, body, files));
    return await pending.completer.future;
  }

  Future<void> _deliver(
    int what,
    String id,
    _Pending pending,
    Map<String, Object?>? body,
    List<Map<String, Object?>> files,
  ) async {
    try {
      await channel.invokeMethod<void>('send', {
        'what': what,
        'id': id,
        'body': body == null ? null : jsonEncode(body),
        'files': files,
      });
    } on MissingPluginException {
      _fail(id, const PhoneClaudeException(PhoneClaudeException.notInstalled));
    } on PlatformException catch (error) {
      _fail(id, PhoneClaudeException('bad_request', error.message ?? ''));
    } on Object catch (error) {
      // A schema that is not JSON, for one.
      _fail(id, PhoneClaudeException('bad_request', '$error'));
    }
  }

  void _arm(String id, _Pending pending, Duration wait) {
    pending.timer?.cancel();
    pending.timer = Timer(wait, () {
      _fail(id, const PhoneClaudeException(PhoneClaudeException.timeout));
      unawaited(_tellCancel(id));
    });
  }

  static bool get _onAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// The plugin answers only once the service has the message.
  Future<bool> _tellCancel(String id) async {
    // Nothing ever runs from here.
    if (!_onAndroid) return true;
    try {
      await channel
          .invokeMethod<void>('send', {'what': _cancel, 'id': id})
          .timeout(statusWait);
      return true;
    } on MissingPluginException {
      return true;
    } on PlatformException {
      return false;
    } on TimeoutException {
      return false;
    }
  }

  void _fail(String id, PhoneClaudeException error) {
    final pending = _pending.remove(id);
    if (pending == null) return;
    pending.timer?.cancel();
    pending.completer.completeError(error);
  }

  Future<Object?> _onReply(MethodCall call) async {
    final reply = (call.arguments as Map<Object?, Object?>)
        .cast<String, Object?>();
    final id = _string(reply['id'], '');
    final pending = _pending[id];
    if (pending == null) return null;
    switch (reply['what']) {
      case _state:
        _onState(id, pending, reply);
      case _done || _statusReply:
        _pending.remove(id);
        pending.timer?.cancel();
        pending.completer.complete(reply);
      case _failed:
        final resets = reply['resetsAt'];
        _fail(
          id,
          PhoneClaudeException(
            _string(reply['code'], 'model_error'),
            _string(reply['detail'], ''),
            resets is int && resets > 0
                ? DateTime.fromMillisecondsSinceEpoch(resets * 1000)
                : null,
          ),
        );
    }
    return null;
  }

  void _onState(String id, _Pending pending, Map<String, Object?> reply) {
    final Map<String, Object?> body;
    try {
      body = _body(reply);
    } on PhoneClaudeException {
      return;
    }
    final state = _string(body['state'], '');
    _arm(
      id,
      pending,
      state == 'queued' ? queueWait + pending.timeout : pending.timeout,
    );
    pending.onState?.call(
      PhoneState(state, engine: _string(body['engine'], 'claude')),
    );
  }
}

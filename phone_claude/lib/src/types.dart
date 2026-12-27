/// What travels between an app and claude-phone.
library;

import 'dart:math';

import 'package:flutter/foundation.dart';

const _letters = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

/// A new ULID, the id of one request.
String phoneUlid([DateTime? now, Random? random]) {
  final source = random ?? Random.secure();
  var left = (now ?? DateTime.now()).millisecondsSinceEpoch;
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

/// Which model may answer.
enum PhoneEngine {
  /// Claude, and the small model when Claude cannot.
  auto,

  /// Claude only.
  claude,

  /// The small model only.
  local,
}

/// Who answered.
enum AnsweredBy {
  /// The owner's PC.
  desktop,

  /// Claude Code on the phone.
  phoneClaude,

  /// The small model on the phone: less sure.
  phoneModel,
}

/// A shorter system prompt and prompt for the small model.
@immutable
class PhoneLocal {
  /// Creates it. Aim under 1500 tokens in all.
  const PhoneLocal({required this.prompt, this.system = ''});

  /// The system prompt.
  final String system;

  /// The prompt.
  final String prompt;
}

/// A file attached to a request, under a plain [name] (no slashes).
@immutable
class PhoneFile {
  /// A file held in memory.
  const PhoneFile.bytes(this.name, Uint8List this.bytes) : path = null;

  /// A file on this phone that the app can read.
  const PhoneFile.path(this.name, String this.path) : bytes = null;

  /// The name the prompt refers to.
  final String name;

  /// The content, or null when [path] is set.
  final Uint8List? bytes;

  /// Where the content is, or null when [bytes] is set.
  final String? path;
}

/// One question for the phone.
class PhoneAsk {
  /// Creates it. Pass the [id] of the desktop request to keep one id.
  PhoneAsk({
    required this.prompt,
    this.system = '',
    String? id,
    this.engine = PhoneEngine.auto,
    this.model = 'sonnet',
    this.effort = 'low',
    this.schema,
    this.tools = const [],
    this.timeout = const Duration(seconds: 180),
    this.local,
    this.files = const [],
  }) : id = id ?? phoneUlid();

  /// The ULID of this request; the same id joins a running one.
  final String id;

  /// The system prompt for Claude.
  final String system;

  /// The prompt for Claude.
  final String prompt;

  /// Which model may answer.
  final PhoneEngine engine;

  /// The Claude model.
  final String model;

  /// The Claude effort.
  final String effort;

  /// A JSON schema the answer must follow, or null for plain text.
  final Map<String, Object?>? schema;

  /// Of `WebSearch`, `WebFetch`, `Read` (attached files only).
  final List<String> tools;

  /// How long the model may work.
  final Duration timeout;

  /// The prompts for the small model; null uses [system] and [prompt].
  final PhoneLocal? local;

  /// Attached files.
  final List<PhoneFile> files;

  /// The ASK body of the contract.
  Map<String, Object?> toJson() => {
    'v': 1,
    'engine': engine.name,
    'model': model,
    'effort': effort,
    'system': system,
    'prompt': prompt,
    'schema': schema,
    'tools': tools,
    'timeout_s': timeout.inSeconds,
    'local': local == null
        ? null
        : {'system': local!.system, 'prompt': local!.prompt},
  };
}

/// The answer to a [PhoneAsk].
@immutable
class PhoneAnswer {
  /// Creates it.
  const PhoneAnswer({
    this.text = '',
    this.data,
    this.engine = 'claude',
    this.model = '',
  });

  /// The answer as text.
  final String text;

  /// The parsed answer when a schema was sent, else null.
  final Object? data;

  /// `claude` or `local`.
  final String engine;

  /// The model's name.
  final String model;

  /// Who to name on screen.
  AnsweredBy get by =>
      engine == 'local' ? AnsweredBy.phoneModel : AnsweredBy.phoneClaude;
}

/// What a running request is doing.
@immutable
class PhoneState {
  /// Creates it.
  const PhoneState(this.state, {this.engine = 'claude'});

  /// `queued`, `starting`, `thinking` or `loading_model`.
  final String state;

  /// `claude` or `local`.
  final String engine;
}

/// What the phone can do now.
@immutable
class PhoneStatus {
  /// Creates it.
  const PhoneStatus({
    this.claude = 'ready',
    this.online = true,
    this.local = 'absent',
    this.localPercent = 0,
    this.localModel = '',
  });

  /// `ready`, `not_set_up`, `not_logged_in` or `limit`.
  final String claude;

  /// Whether the phone has a network.
  final bool online;

  /// `ready`, `downloading`, `absent` or `too_little_space`.
  final String local;

  /// How much of the small model is downloaded, 0 to 100.
  final int localPercent;

  /// The small model's name.
  final String localModel;

  /// Whether a request for [engine] could be answered now.
  bool canAnswer([PhoneEngine engine = PhoneEngine.auto]) {
    final byClaude = claude == 'ready' && online;
    final byModel = local == 'ready';
    return switch (engine) {
      PhoneEngine.auto => byClaude || byModel,
      PhoneEngine.claude => byClaude,
      PhoneEngine.local => byModel,
    };
  }
}

/// A server running in claude-phone's Debian, on 127.0.0.1.
@immutable
class PhoneBackend {
  /// Creates it.
  const PhoneBackend({required this.port, required this.token});

  /// The port on 127.0.0.1.
  final int port;

  /// The bearer token; never log it.
  final String token;

  /// The base address. The app must allow cleartext to 127.0.0.1.
  Uri get url => Uri(scheme: 'http', host: '127.0.0.1', port: port);

  /// The header every request needs.
  Map<String, String> get headers => {'Authorization': 'Bearer $token'};
}

/// The phone gave no answer.
class PhoneClaudeException implements Exception {
  /// Creates it.
  const PhoneClaudeException(this.code, [this.detail = '', this.resetsAt]);

  /// claude-phone is not here: another platform, or not installed.
  static const notInstalled = 'not_installed';

  /// The service went away in the middle.
  static const disconnected = 'disconnected';

  /// No answer in time.
  static const timeout = 'timeout';

  /// The request was cancelled.
  static const cancelled = 'cancelled';

  /// One of the contract's codes.
  final String code;

  /// Words for a log.
  final String detail;

  /// When the Claude limit ends, when known.
  final DateTime? resetsAt;

  @override
  String toString() =>
      'PhoneClaudeException($code${detail.isEmpty ? '' : ': $detail'})';
}

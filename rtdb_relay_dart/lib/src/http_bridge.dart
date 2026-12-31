/// Lets a phone app use one HTTP server that listens only on this PC.
///
/// No port opens. The app writes a sealed `http` request `{"method", "path",
/// "query", "body", "sent_at"}` to the relay; this worker sends it to the
/// loopback server and seals the answer `{"status", "type", "gz"}` (`gz` is
/// base64 of the gzipped bytes). Only the owner's signed-in account can write
/// to the database, and only a holder of the sync passphrase can seal a
/// request, so anything else is refused before it reaches the server.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:args/args.dart';
import 'package:crdt_sync/crdt_sync.dart' show Argon2Params;
import 'package:rtdb_relay_dart/src/layout.dart';
import 'package:rtdb_relay_dart/src/relay_log.dart';
import 'package:rtdb_relay_dart/src/request_server.dart';
import 'package:rtdb_relay_dart/src/rtdb_stream.dart' show Sleep;
import 'package:rtdb_relay_dart/src/sealer.dart';
import 'package:rtdb_relay_dart/src/signin.dart';
import 'package:rtdb_relay_dart/src/unlock.dart';

const _loopback = {'127.0.0.1', 'localhost', '::1'};
const _methods = {'GET', 'POST'};

// Plain names only: no "..", no percent codes, no second host.
final _path = RegExp(r'^(?:/(?!\.{1,2}(?:/|$))[A-Za-z0-9._~@:+-]+)+$');

/// An older request must never act later.
const Duration kStale = Duration(seconds: 120);

/// How long a started server may take before it listens.
const Duration kStartLimit = Duration(seconds: 30);

/// How long the server may be silent.
const Duration kAnswerLimit = Duration(seconds: 170);

/// The wait before the worker connects again.
const Duration kReconnectWait = Duration(seconds: 15);

/// Sealed and in base64 this stays under the 10 MB of one value.
const int kMaxAnswerBytes = 6000000;

/// The loopback server, and what the phone may ask of it.
class BridgeTarget {
  /// Throws a [FormatException] for any server that is not on this PC.
  new(
    this.base, {
    this.prefix = '/api/',
    this.headers = const {},
    this.start = const [],
  }) {
    final url = Uri.tryParse(base);
    if (url == null ||
        url.scheme != 'http' ||
        !_loopback.contains(url.host) ||
        url.path.isNotEmpty ||
        url.hasQuery ||
        url.hasFragment) {
      throw FormatException('not a server on this PC: $base');
    }
  }

  /// `http://127.0.0.1:PORT`.
  final String base;

  /// How each path must start.
  final String prefix;

  /// What each request carries, such as a secret of the server.
  final Map<String, String> headers;

  /// The command that starts the server; empty when there is none.
  final List<String> start;
}

typedef _Call = ({String method, Uri url, List<int>? body});

/// No whole answer. It may have run, so it is never sent again.
RequestError _broken(Object error) => RequestError(
  'broken',
  'the server on the PC broke off (${error.runtimeType})',
);

/// Answers `http` requests with what the loopback server says.
class Bridge {
  /// Forwards to [target]; the tests replace the rest.
  new(
    this.target, {
    DateTime Function()? clock,
    Sleep? sleep,
    this.log = logToStderr,
    this.answerLimit = kAnswerLimit,
    this.maxBytes = kMaxAnswerBytes,
  }) : _clock = clock ?? DateTime.now,
       _sleep = sleep ?? Future<void>.delayed {
    // A proxy in the environment must not see this.
    _http.findProxy = (_) => 'DIRECT';
  }

  /// The server.
  final BridgeTarget target;

  /// Where a start of the server is reported.
  final RelayLog log;

  /// How long the server may be silent.
  final Duration answerLimit;

  /// The largest answer that still fits in the relay.
  final int maxBytes;

  final DateTime Function() _clock;
  final Sleep _sleep;
  final HttpClient _http = HttpClient();

  /// The last wait for the server to start; the next one queues behind it.
  Future<void> _starting = Future.value();

  /// Serves one request; a [RequestError] says why not.
  Future<Map<String, Object?>> handle(Map<String, Object?> body) async {
    final call = _checked(body);
    HttpClientRequest request;
    try {
      request = await _open(call);
    } on IOException {
      request = await _openAfterStart(call);
    }
    return await _exchange(request, call);
  }

  /// Drops the connections to the server.
  void close() => _http.close(force: true);

  _Call _checked(Map<String, Object?> body) {
    final sent = body['sent_at'];
    final now = _clock().millisecondsSinceEpoch;
    if (sent is! num || (now - sent).abs() > kStale.inMilliseconds) {
      throw const RequestError(
        'stale',
        'this request is too old, or a clock is wrong',
      );
    }
    final method = body['method'];
    final path = body['path'];
    final query = body['query'] ?? const <String, Object?>{};
    final text = body['body'];
    if (method is! String ||
        !_methods.contains(method) ||
        path is! String ||
        !_path.hasMatch(path) ||
        !path.startsWith(target.prefix) ||
        query is! Map ||
        text is! String?) {
      throw const RequestError('forbidden', 'the phone may not ask for this');
    }
    final search = [
      for (final MapEntry(:key, :value) in query.entries)
        '${Uri.encodeComponent('$key')}=${Uri.encodeComponent('$value')}',
    ].join('&');
    final question = search.isEmpty ? '' : '?$search';
    return (
      method: method,
      url: Uri.parse('${target.base}$path$question'),
      body: text == null ? null : utf8.encode(text),
    );
  }

  /// Connects; nothing is sent yet, so a failure here ran nothing.
  Future<HttpClientRequest> _open(_Call call) =>
      _http.openUrl(call.method, call.url);

  /// Starts the server and connects, one caller at a time.
  Future<HttpClientRequest> _openAfterStart(_Call call) async {
    final before = _starting;
    final mine = Completer<void>();
    _starting = mine.future;
    await before;
    try {
      const step = Duration(milliseconds: 500);
      var waited = Duration.zero;
      while (true) {
        try {
          return await _open(call);
        } on IOException {
          if (target.start.isEmpty || waited >= kStartLimit) {
            throw const RequestError(
              'server_down',
              'the server on the PC does not run',
              retry: true,
            );
          }
        }
        if (waited == Duration.zero) await _start();
        await _sleep(step);
        waited += step;
      }
    } finally {
      mine.complete();
    }
  }

  Future<void> _start() async {
    log('INFO', 'starting the server');
    try {
      // Its output joins the log of this worker, as with the Python one.
      await Process.start(
        target.start.first,
        target.start.sublist(1),
        mode: ProcessStartMode.inheritStdio,
      );
    } on ProcessException catch (error) {
      throw RequestError(
        'server_down',
        'the server on the PC cannot start (${error.message})',
      );
    }
  }

  Future<Map<String, Object?>> _exchange(
    HttpClientRequest request,
    _Call call,
  ) async {
    final HttpClientResponse answer;
    final bytes = BytesBuilder(copy: false);
    try {
      request
        ..followRedirects = false
        // A kept connection can break after the next request was sent.
        ..persistentConnection = false;
      target.headers.forEach(request.headers.set);
      final body = call.body;
      if (body != null) {
        request.headers.set('content-type', 'application/json');
      }
      request.contentLength = body?.length ?? 0;
      if (body != null) request.add(body);
      answer = await request.close().timeout(answerLimit);
      await for (final chunk in answer.timeout(answerLimit)) {
        bytes.add(chunk);
        if (bytes.length > maxBytes) break;
      }
    } on Exception catch (error) {
      request.abort();
      throw _broken(error);
    }
    if (bytes.length > maxBytes) {
      throw const RequestError(
        'too_big',
        'the answer is too big for the phone',
      );
    }
    return {
      'status': answer.statusCode,
      'type': answer.headers['content-type']?.join(', ') ?? '',
      'gz': base64.encode(gzip.encode(bytes.takeBytes())),
    };
  }
}

/// The nodes that the bridge and the app use under [base].
RelayLayout bridgeLayout(String base) =>
    RelayLayout(base, clear: kRelayClear, units: kRelayUnits);

/// Answers the app until something fails.
Future<void> serveBridge(
  Endpoint endpoint,
  String passphrase,
  String root,
  Bridge bridge, {
  Argon2Params params = Argon2Params.recommended,
  RelayLog log = logToStderr,
}) async {
  final layout = bridgeLayout(root);
  final db = endpoint.client(layout);
  try {
    final key = await unlockRelay(db, passphrase, params: params);
    db.sealer = RelaySealer(key.cipher(), layout: layout);
    // A request from before this start must never act now.
    await db.delete('${layout.root}/requests');
    // install_http_bridge.sh looks for this line.
    log('INFO', 'connected');
    await RequestServer(db, 'pc', {'http': bridge.handle}, log: log).run();
  } finally {
    db.close();
  }
}

/// Serves for ever; after a failure it says why and connects again.
Future<Never> runBridge(BridgeOptions options) async {
  final bridge = Bridge(options.target);
  while (true) {
    try {
      await serveBridge(
        await connect(options.app),
        await readPassphrase(),
        options.root,
        bridge,
      );
    } on Object catch (error) {
      // No failure may end the worker.
      logToStderr('WARNING', 'not connected: ${describeError(error)}');
    }
    await Future<void>.delayed(kReconnectWait);
  }
}

/// The command line of the worker.
class BridgeOptions {
  /// Creates the options.
  const new(this.app, this.root, this.target);

  /// Reads [argv]; throws a [FormatException] that says what is wrong.
  factory parse(List<String> argv) {
    final args = parser.parse(argv);
    String need(String name) =>
        args.option(name) ?? (throw FormatException('--$name is required'));
    final (app, root, base) = (need('app'), need('root'), need('base'));
    final headers = <String, String>{};
    for (final line in args.multiOption('header')) {
      final colon = line.indexOf(':');
      if (colon < 1) {
        throw FormatException('--header wants NAME:VALUE, not "$line"');
      }
      headers[line.substring(0, colon)] = line.substring(colon + 1).trim();
    }
    for (final line in args.multiOption('header-file')) {
      final colon = line.indexOf(':');
      if (colon < 1 || colon == line.length - 1) {
        throw FormatException('--header-file wants NAME:PATH, not "$line"');
      }
      final path = line.substring(colon + 1);
      final String value;
      try {
        value = File(path).readAsStringSync(encoding: ascii).trim();
      } on FileSystemException catch (error) {
        final why = error.osError?.message ?? error.message;
        throw FormatException('--header-file: cannot read $path: $why');
      }
      if (value.isEmpty) {
        throw FormatException('--header-file: $path is empty');
      }
      headers[line.substring(0, colon)] = value;
    }
    final target = BridgeTarget(
      base,
      prefix: args.option('prefix')!,
      headers: headers,
      start: args.rest,
    );
    return BridgeOptions(app, root, target);
  }

  /// The options, with the names of the Python worker.
  static final ArgParser parser = ArgParser()
    ..addOption('app', help: 'folder in ~/.config (required)')
    ..addOption('root', help: 'e.g. pacmangui/v1 (required)')
    ..addOption('base', help: 'http://127.0.0.1:PORT (required)')
    ..addOption('prefix', help: 'paths the phone may ask', defaultsTo: '/api/')
    ..addMultiOption(
      'header',
      help: 'sent with each request',
      valueHelp: 'NAME:VALUE',
      splitCommas: false,
    )
    ..addMultiOption(
      'header-file',
      help: 'the same, for a secret: other users can read a command line',
      valueHelp: 'NAME:PATH',
      splitCommas: false,
    )
    ..addFlag('help', abbr: 'h', help: 'show this', negatable: false);

  /// The folder in `~/.config` with the session.
  final String app;

  /// The root of the app in the database, before the e2e suffix.
  final String root;

  /// The server.
  final BridgeTarget target;
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:python_compat/python_compat.dart';

/// The host cannot be asked: the caller falls back to the cache.
class Offline implements Exception {
  /// Creates the error.
  const Offline(this.message);

  /// What could not be reached, and why.
  final String message;

  @override
  String toString() => message;
}

const Duration _probeLimit = Duration(seconds: 2);
const Duration _httpLimit = Duration(seconds: 10);
const int _attempts = 3;
// The resolver says "ask again", not "no such host".
const int _eaiAgain = -3;
const String _agent =
    'kuhyx-dependency-freshness (+https://github.com/kuhyx/utils)';

/// The only part that touches the network.
///
/// Each host is resolved and probed once per run: about 900 lookups at once
/// made the router drop DNS queries of the whole LAN. With a budget, all
/// network time of the run ends there, and a later lookup is [Offline].
class Net {
  /// Creates the access; without a budget it may take as long as it needs.
  Net({this.offline = false, this._budget}) : _clock = Stopwatch()..start();

  /// Whether every lookup fails at once.
  final bool offline;

  final Duration? _budget;
  final Stopwatch _clock;
  final Map<String, Future<bool>> _reachable = {};
  final Map<String, InternetAddress> _addresses = {};
  late final HttpClient _client = HttpClient()
    ..userAgent = _agent
    ..connectionFactory = (url, _, _) async =>
        ConnectionTask.fromSocket(_open(url), () {});

  /// [limit], cut to what is left of the budget; zero or less: nothing left.
  Duration timeLeft(Duration limit) {
    if (_budget == null) return limit;
    final left = _budget - _clock.elapsed;
    return left < limit ? left : limit;
  }

  /// Ends open connections, or the program waits for them.
  void close() => _client.close(force: true);

  Future<Socket> _connect(String host, int port, Duration limit) async {
    final known = _addresses[host];
    final socket = await Socket.connect(known ?? host, port, timeout: limit);
    _addresses[host] = socket.remoteAddress;
    return socket;
  }

  Future<Socket> _open(Uri url) async {
    final socket = await _connect(url.host, url.port, _httpLimit * _attempts);
    if (!url.isScheme('https')) return socket;
    return await SecureSocket.secure(socket, host: url.host);
  }

  /// One TCP connect per host, remembered for the run.
  Future<bool> reachable(Uri url) async {
    if (offline || timeLeft(_probeLimit) <= Duration.zero) return false;
    final port = url.port == 0 ? 80 : url.port;
    return await (_reachable[url.host] ??= _probe(url.host, port));
  }

  Future<bool> _probe(String host, int port) async {
    for (var attempt = 1; ; attempt++) {
      final left = timeLeft(_probeLimit);
      if (left <= Duration.zero) return false;
      try {
        (await _connect(host, port, left)).destroy();
        return true;
      } on SocketException catch (error) {
        final again = error.osError?.errorCode == _eaiAgain;
        if (!again || attempt == _attempts) return false;
      }
    }
  }

  /// The body behind [url]; null for a 404. Throws [Offline].
  ///
  /// A slow registry is asked again with more time; a status is an answer.
  Future<List<int>?> bytes(String url, {String? accept}) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !await reachable(uri)) throw Offline(url);
    for (var attempt = 1; ; attempt++) {
      final left = timeLeft(_httpLimit * attempt);
      if (left <= Duration.zero) throw Offline('$url: out of time');
      try {
        return await _get(uri, accept, left);
      } on Offline {
        rethrow;
      } on Exception catch (error) {
        if (attempt == _attempts) throw Offline('$url: $error');
      }
    }
  }

  Future<List<int>?> _get(Uri url, String? accept, Duration limit) async {
    final request = await _client.getUrl(url).timeout(limit);
    try {
      request.maxRedirects = 10;
      if (accept != null) {
        request.headers.set(HttpHeaders.acceptHeader, accept);
      }
      final response = await request.close().timeout(limit);
      if (response.statusCode != HttpStatus.ok) {
        request.abort();
        if (response.statusCode == HttpStatus.notFound) return null;
        throw Offline('$url: HTTP ${response.statusCode}');
      }
      final body = BytesBuilder(copy: false);
      await response.timeout(limit).forEach(body.add);
      return body.takeBytes();
    } on TimeoutException {
      request.abort();
      rethrow;
    }
  }

  /// [bytes] as text; Maven's metadata is XML.
  Future<String?> text(String url, {String? accept}) async {
    final body = await bytes(url, accept: accept);
    if (body == null) return null;
    try {
      return utf8.decode(body);
    } on FormatException catch (error) {
      throw Offline('$url: ${error.message}');
    }
  }

  /// [bytes] as JSON; null when the package is not there.
  Future<Object?> json(String url, {String? accept}) async {
    final body = await text(url, accept: accept);
    if (body == null) return null;
    try {
      return pythonJsonDecode(body);
    } on FormatException catch (error) {
      throw Offline('$url: ${error.message}');
    }
  }

  /// Every `<sha>\t<ref>` line of `git ls-remote`. No GitHub API: that one
  /// allows 60 requests an hour.
  Future<List<String>> lsRemote(
    String remote, [
    List<String> options = const [],
  ]) async {
    const most = Duration(seconds: 20);
    if (!await reachable(Uri.parse(remote)) ||
        timeLeft(most) <= Duration.zero) {
      throw Offline(remote);
    }
    final Process git;
    try {
      git = await Process.start('git', ['ls-remote', ...options, remote]);
    } on ProcessException catch (error) {
      throw Offline('$remote: ${error.message}');
    }
    final timer = Timer(timeLeft(most), () => git.kill(ProcessSignal.sigkill));
    unawaited(git.stderr.drain<void>());
    final out = await git.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    final code = await git.exitCode;
    timer.cancel();
    if (code != 0) throw Offline('$remote: git ls-remote exit $code');
    return pythonSplitLines(
      out,
    ).map(pythonStrip).where((line) => line.isNotEmpty).toList();
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chromium/chromium.dart';
import 'package:flutter_web_drive/src/errors.dart';

/// The page of the app in our headless browser.
class DrivenPage {
  DrivenPage._(this._session);

  /// Attaches to the headless browser on [port]; refuses one with a window.
  static Future<DrivenPage> attach(int port) async {
    final version = await probe(port);
    if (version == null) {
      throw DriveError(
        'connect',
        'no browser on CDP port $port; run start first',
        exitBrowser,
      );
    }
    final agent = '${version['User-Agent'] ?? '?'}';
    if (!agent.contains('HeadlessChrome')) {
      throw DriveError(
        'connect',
        'CDP port $port is not headless ($agent); refusing to drive it',
        exitUnsafe,
      );
    }
    try {
      final url = _pick(await _get(port, '/json'));
      return DrivenPage._(await CdpSession.connect(url));
    } on CdpError catch (error) {
      throw DriveError('connect', error.message, exitBrowser);
    } on IOException catch (error) {
      throw DriveError('connect', '$error', exitBrowser);
    }
  }

  /// What `/json/version` says on [port]; null when nothing answers there.
  ///
  /// An answer that is not JSON comes from some other program: an empty map,
  /// which no caller takes for our browser.
  static Future<Map<String, Object?>?> probe(int port) async {
    try {
      final answer = await _get(port, '/json/version');
      return answer is Map<String, Object?> ? answer : const {};
    } on IOException {
      return null;
    }
  }

  static Future<Object?> _get(int port, String path) async {
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    try {
      return await () async {
        final request = await client.getUrl(
          Uri.parse('http://127.0.0.1:$port$path'),
        );
        final answer = await request.close();
        final text = await utf8.decodeStream(answer);
        if (answer.statusCode >= 400) {
          throw HttpException('$path: ${answer.statusCode}');
        }
        return jsonDecode(text) as Object?;
      }().timeout(const Duration(seconds: 2));
    } on TimeoutException {
      throw HttpException('$path: no answer in 2s');
    } on FormatException {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// The address of the app: a page, and not one of the browser itself if
  /// there is another.
  static String _pick(Object? targets) {
    final pages = [
      if (targets is List<Object?>)
        for (final target in targets)
          if (target is Map<String, Object?> && target['type'] == 'page')
            target,
    ];
    final page =
        pages
            .where((page) => !'${page['url'] ?? ''}'.startsWith('chrome'))
            .firstOrNull ??
        pages.firstOrNull;
    if (page?['webSocketDebuggerUrl'] case final String url) return url;
    throw const DriveError(
      'connect',
      'no page target in the browser',
      exitBrowser,
    );
  }

  final CdpSession _session;

  /// Gives one command and returns its result.
  Future<Map<String, Object?>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    try {
      return await _session.call(method, params);
    } on CdpError catch (error) {
      throw DriveError(
        'cdp',
        error.message,
        error.lost ? exitBrowser : exitFail,
      );
    }
  }

  /// The value of [expression] in the page; a promise is waited for.
  Future<Object?> evaluate(String expression) async {
    final answer = await call('Runtime.evaluate', {
      'expression': expression,
      'returnByValue': true,
      'awaitPromise': true,
    });
    if (answer['exceptionDetails'] case final Map<String, Object?> thrown) {
      final exception = thrown['exception'];
      final text = exception is Map ? exception['description'] : null;
      final why = text is String && text.isNotEmpty
          ? text
          : '${thrown['text'] ?? 'exception'}';
      throw DriveError('eval', why.split('\n').first);
    }
    return (answer['result'] as Map<String, Object?>?)?['value'];
  }

  /// Turns [domains] on and returns what they say, until they are [quiet].
  Future<List<CdpEvent>> eventsOf(
    List<String> domains, {
    Duration quiet = const Duration(milliseconds: 500),
  }) async {
    final seen = <CdpEvent>[];
    final done = Completer<void>();
    void end() => done.isCompleted ? null : done.complete();
    Timer? silence;
    final listening = _session.events.listen((event) {
      seen.add(event);
      if (silence != null) {
        silence!.cancel();
        silence = Timer(quiet, end);
      }
    }, onDone: end);
    try {
      for (final domain in domains) {
        await call('$domain.enable');
      }
      silence = Timer(quiet, end);
      await done.future;
    } finally {
      silence?.cancel();
      unawaited(listening.cancel());
    }
    return seen;
  }

  /// Lets go of the page; the browser goes on.
  Future<void> close() => _session.close();
}

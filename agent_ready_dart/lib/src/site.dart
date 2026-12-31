import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agent_ready/src/report.dart';
import 'package:agent_ready/src/url.dart';
import 'package:python_compat/python_compat.dart';

/// The user agent of a normal request.
const String defaultAgent = 'Claude-User/1.0 (+agentready-check)';

const int _maxBody = 5 * 1024 * 1024;
const int _maxRedirects = 10;
const int _parallel = 8;

const Map<String, String> _types = {
  '.html': 'text/html',
  '.md': 'text/markdown',
  '.txt': 'text/plain',
  '.xml': 'application/xml',
  '.json': 'application/json',
};

/// UTF-8 [bytes] as text: bad bytes become U+FFFD, a byte order mark stays.
String lenientText(List<int> bytes) {
  final text = utf8.decode(bytes, allowMalformed: true);
  return switch (bytes) {
    [0xef, 0xbb, 0xbf, ...] => '\ufeff$text',
    _ => text,
  };
}

/// A fetched resource.
class Response {
  /// Creates a response; the names in [headers] are lowercase.
  Response(this.status, this.type, this.body, [this.headers = const {}]);

  /// The status after all redirects.
  final int status;

  /// The bare media type, lowercase; empty if the server sent none.
  final String type;

  /// The body, at most 5 MB of it.
  final List<int> body;

  /// The headers; those sent more than once are joined by `, `.
  final Map<String, String> headers;

  /// [body] as text.
  late final String text = lenientText(body);
}

/// What the checks look at: one `get` for a build folder and a live site.
abstract class Site {
  /// Creates a site that answers for [origin], as in `https://example.org`.
  Site(this.origin);

  /// Links to this origin are on the site. A build folder learns its origin
  /// from its own robots.txt or sitemap.
  String origin;

  final Map<(String, String), Future<Response>> _cache = {};

  /// Whether headers and content types are real.
  bool get live;

  /// Gets [path] once.
  Future<Response> fetch(String path, String agent);

  /// The path of [url] on this site, seen from the page [base]; null if it
  /// leads elsewhere.
  String? toPath(String url, [String base = '/']) {
    final to = SplitUrl('$origin$base').join(pythonStrip(url));
    if (to.scheme != 'http' && to.scheme != 'https') return null;
    if (to.host != SplitUrl(origin).host) return null;
    return to.path.isEmpty ? '/' : to.path;
  }

  /// [fetch], with its answer or its network failure kept.
  Future<Response> get(String path, [String agent = defaultAgent]) =>
      _cache[(path, agent)] ??= fetch(path, agent);

  /// Gets every path as every agent ahead of time, eight at once.
  Future<void> prefetch(
    List<String> paths, [
    List<String> agents = const [defaultAgent],
  ]) async {
    if (!live) return;
    final todo = [
      for (final path in paths.toSet())
        for (final agent in agents) (path, agent),
    ].iterator;
    Future<void> work() async {
      while (todo.moveNext()) {
        final (path, agent) = todo.current;
        try {
          await get(path, agent);
        } on Undeterminable {
          // The check that needs this path meets the same failure.
        }
      }
    }

    await Future.wait([for (var i = 0; i < _parallel; i++) work()]);
  }
}

/// A build folder, served as a static host does it.
class DirSite extends Site {
  /// Creates a site for the folder [root].
  DirSite(String root)
    : _root = _resolve(File(root).absolute.path),
      super('https://dist.invalid');

  final String _root;

  @override
  bool get live => false;

  /// [path] without links, as far as it exists.
  static String _resolve(String path) {
    if (path == '/') return path;
    if (FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound) {
      return File(path).resolveSymbolicLinksSync();
    }
    final parent = _resolve(File(path).parent.path);
    final name = path.substring(path.lastIndexOf('/') + 1);
    return switch (name) {
      '' || '.' => parent,
      '..' => File(parent).parent.path,
      _ => parent == '/' ? '/$name' : '$parent/$name',
    };
  }

  /// The file a static host would serve for [path], or null.
  String? fileFor(String path) {
    final name = unquote(path).replaceFirst(RegExp('^/+'), '');
    if (name.contains('\x00')) return null;
    final base = _resolve(PythonPath('$_root/$name').text);
    if (base != _root && !base.startsWith('$_root/')) return null;
    final candidates = path.endsWith('/') || name.isEmpty
        ? ['$base/index.html']
        : [base, '$base.html', '$base/index.html'];
    return candidates.where(FileSystemEntity.isFileSync).firstOrNull;
  }

  @override
  Future<Response> fetch(String path, String agent) async {
    final file = fileFor(path);
    if (file != null) {
      return Response(
        200,
        _types[PythonPath(file).suffix] ?? 'application/octet-stream',
        File(file).readAsBytesSync(),
      );
    }
    final fallback = File('$_root/404.html');
    return Response(
      404,
      'text/html',
      fallback.existsSync() ? fallback.readAsBytesSync() : const [],
    );
  }
}

/// A live site.
class HttpSite extends Site {
  /// Creates a site for the origin of [url]. One wait takes at most [timeout],
  /// and all requests together [budget].
  HttpSite(
    String url, {
    this.timeout = const Duration(seconds: 8),
    this.budget = const Duration(seconds: 45),
  }) : super(SplitUrl(url).origin);

  /// The longest wait for one answer.
  final Duration timeout;

  /// The time for all requests together.
  final Duration budget;

  final Stopwatch _clock = Stopwatch()..start();
  final HttpClient _client = HttpClient()..autoUncompress = false;

  @override
  bool get live => true;

  /// Drops the open connections.
  void close() => _client.close(force: true);

  @override
  Future<Response> fetch(String path, String agent) =>
      request(path, agent: agent);

  /// A GET, or a POST of [data]. An HTTP error is an answer like any other;
  /// no answer at all throws [Undeterminable].
  Future<Response> request(
    String path, {
    String agent = defaultAgent,
    String? data,
    Map<String, String> headers = const {},
  }) async {
    final left = budget - _clock.elapsed;
    if (left < const Duration(seconds: 1)) {
      throw const Undeterminable('overall time budget used up');
    }
    final wait = left < timeout ? left : timeout;
    try {
      return await _follow(Uri.parse('$origin$path'), data, {
        'user-agent': agent,
        'accept': '*/*',
        'accept-encoding': 'identity',
        ...headers,
      }, wait);
    } on TimeoutException {
      throw Undeterminable('$path: timed out');
    } on IOException catch (error) {
      throw Undeterminable('$path: $error');
    } on FormatException catch (error) {
      throw Undeterminable('$path: ${error.message}');
    }
  }

  /// Follows redirects by hand: the client itself stops after five, and does
  /// not turn a redirected POST into a GET.
  Future<Response> _follow(
    Uri start,
    String? data,
    Map<String, String> headers,
    Duration wait,
  ) async {
    var (url, body) = (start, data);
    for (var hop = 0; ; hop++) {
      if (url.host.isEmpty) throw FormatException('no host in $url');
      final request = await _client
          .openUrl(body == null ? 'GET' : 'POST', url)
          .timeout(wait);
      request.followRedirects = false;
      headers.forEach(request.headers.set);
      if (body != null) {
        final bytes = utf8.encode(body);
        request
          ..contentLength = bytes.length
          ..add(bytes);
      }
      final answer = await request.close().timeout(wait);
      final location = answer.headers.value('location');
      final to = location == null ? null : url.resolve(location);
      final moved = switch (answer.statusCode) {
        301 || 302 || 303 => true,
        307 || 308 => body == null,
        _ => false,
      };
      if (!moved || to == null || !_web(to) || hop == _maxRedirects) {
        return await _read(answer, wait);
      }
      await answer.drain<void>().timeout(wait);
      url = to;
      body = null;
    }
  }

  static bool _web(Uri url) => url.isScheme('http') || url.isScheme('https');

  static Future<Response> _read(
    HttpClientResponse answer,
    Duration wait,
  ) async {
    final body = BytesBuilder(copy: false);
    await for (final chunk in answer.timeout(wait)) {
      body.add(chunk);
      if (body.length >= _maxBody) break;
    }
    final headers = <String, String>{};
    answer.headers.forEach((name, values) => headers[name] = values.join(', '));
    final type = (headers['content-type'] ?? '').split(';').first;
    final bytes = body.takeBytes();
    return Response(
      answer.statusCode,
      pythonStrip(type).toLowerCase(),
      bytes.length > _maxBody ? bytes.sublist(0, _maxBody) : bytes,
      headers,
    );
  }
}

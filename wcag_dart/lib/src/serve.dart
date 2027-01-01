import 'dart:async';
import 'dart:io';

const Map<String, String> _types = {
  'html': 'text/html; charset=utf-8',
  'css': 'text/css; charset=utf-8',
  'js': 'text/javascript; charset=utf-8',
  'mjs': 'text/javascript; charset=utf-8',
  'json': 'application/json',
  'svg': 'image/svg+xml',
  'png': 'image/png',
  'jpg': 'image/jpeg',
  'webp': 'image/webp',
  'woff2': 'font/woff2',
  'wasm': 'application/wasm',
};

/// Serves a folder on a port of its own, as a static host does.
class FolderServer {
  FolderServer._(this._server);

  final HttpServer _server;

  /// Starts it for [folder].
  static Future<FolderServer> start(Directory folder) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final top = folder.resolveSymbolicLinksSync();
    server.listen((request) => unawaited(_answer(request, top)));
    return FolderServer._(server);
  }

  /// Its address, with no slash at the end.
  String get url => 'http://127.0.0.1:${_server.port}';

  /// Ends it.
  Future<void> stop() => _server.close(force: true);

  static Future<void> _answer(HttpRequest request, String top) async {
    final response = request.response;
    try {
      final path = '$top${Uri.decodeComponent(request.uri.path)}';
      final found = [
        path,
        if (path.endsWith('/')) '${path}index.html' else '$path/index.html',
        '$path.html',
      ].map(File.new).where((file) => file.existsSync()).firstOrNull;
      if (found == null ||
          !found.resolveSymbolicLinksSync().startsWith('$top/')) {
        response.statusCode = HttpStatus.notFound;
      } else {
        final end = found.path.split('.').last.toLowerCase();
        response.headers.set(
          HttpHeaders.contentTypeHeader,
          _types[end] ?? 'application/octet-stream',
        );
        await response.addStream(found.openRead());
      }
    } on Exception {
      // The page went away in the middle: there is nobody to tell.
    } finally {
      try {
        await response.close();
      } on Exception {
        // The same.
      }
    }
  }
}

/// The pages in [folder] as paths of a site, at most [most]: one of each
/// folder first, so a thousand pages of one kind do not hide the others.
List<String> pagesIn(Directory folder, {int most = 25}) {
  final top = folder.path.endsWith('/') ? folder.path : '${folder.path}/';
  final groups = <String, List<String>>{};
  final files =
      folder
          .listSync(recursive: true)
          .whereType<File>()
          .map((file) => file.path.substring(top.length))
          .where((name) => name.endsWith('.html'))
          .toList()
        ..sort();
  for (final name in files) {
    final page = name == 'index.html' || name.endsWith('/index.html')
        ? '/${name.substring(0, name.length - 'index.html'.length)}'
        : '/$name';
    final parts = page.split('/')..removeWhere((part) => part.isEmpty);
    final kind = parts.length < 2 ? page : parts.first;
    groups.putIfAbsent(kind, () => []).add(page);
  }
  final picked = <String>[];
  for (var round = 0; picked.length < most; round++) {
    final next = groups.values.where((pages) => pages.length > round);
    if (next.isEmpty) break;
    picked.addAll([for (final pages in next) pages[round]]);
  }
  return picked.take(most).toList();
}

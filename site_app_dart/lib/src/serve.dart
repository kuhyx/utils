import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:site_app/src/files.dart';
import 'package:site_app/src/headers.dart';

const Map<String, String> _types = {
  '.html': 'text/html', '.htm': 'text/html', '.css': 'text/css', //
  '.js': 'text/javascript', '.mjs': 'text/javascript',
  '.json': 'application/json', '.wasm': 'application/wasm',
  '.webmanifest': 'application/manifest+json', '.svg': 'image/svg+xml',
  '.png': 'image/png', '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg',
  '.gif': 'image/gif', '.webp': 'image/webp', '.avif': 'image/avif',
  '.ico': 'image/vnd.microsoft.icon', '.bmp': 'image/bmp',
  '.woff': 'font/woff', '.woff2': 'font/woff2', '.ttf': 'font/ttf',
  '.otf': 'font/otf', '.txt': 'text/plain', '.xml': 'text/xml',
  '.csv': 'text/csv', '.md': 'text/markdown', '.pdf': 'application/pdf',
  '.mp3': 'audio/mpeg', '.ogg': 'audio/ogg', '.oga': 'audio/ogg',
  '.opus': 'audio/ogg', '.wav': 'audio/x-wav', '.m4a': 'audio/mp4',
  '.flac': 'audio/x-flac', '.mp4': 'video/mp4', '.webm': 'video/webm',
  '.gz': 'application/gzip', '.zip': 'application/zip',
};
const int _firstPort = 20000; // below those that the kernel hands out itself
const int _ports = 10000;

/// Serves the folder [root] as `/apps/` on this machine only, with the headers
/// of the live site.
Future<HttpServer> serveApps(PythonPath root, {int port = 0}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  server.defaultResponseHeaders.clear();
  server.listen((request) => unawaited(_answer(root, request)));
  return server;
}

/// Serves [root] on the own port of the app [name], or on a free one when it
/// is taken.
///
/// The build queue of the PC keeps the place of a waiting command only for the
/// same command run again: with a new port each time, the check never got in.
Future<HttpServer> serveOnOwnPort(PythonPath root, String name) async {
  try {
    return await serveApps(root, port: portOf(name));
  } on SocketException {
    return await serveApps(root);
  }
}

/// The own port of the app [name], from the CRC-32 of its name.
int portOf(String name) {
  var crc = 0xffffffff;
  for (final byte in utf8.encode(name)) {
    crc ^= byte;
    for (var bit = 0; bit < 8; bit++) {
      crc = crc.isOdd ? (crc >> 1) ^ 0xedb88320 : crc >> 1;
    }
  }
  return _firstPort + (crc ^ 0xffffffff) % _ports;
}

Future<void> _answer(PythonPath root, HttpRequest request) async {
  final reply = request.response;
  reply.headers
    ..set('Content-Security-Policy', policy)
    ..set(HttpHeaders.cacheControlHeader, 'no-cache');
  try {
    if (request.method != 'GET' && request.method != 'HEAD') {
      reply.statusCode = HttpStatus.methodNotAllowed;
      return;
    }
    final asked = request.uri.path;
    var path = _fileOf(root, asked);
    if (path != null && FileSystemEntity.isDirectorySync(path.text)) {
      if (!asked.endsWith('/')) {
        reply.statusCode = HttpStatus.movedPermanently;
        final to = request.uri.replace(path: '$asked/');
        reply.headers.set(HttpHeaders.locationHeader, '$to');
        return;
      }
      path = path / 'index.html';
    } else if (asked.endsWith('/')) {
      path = null;
    }
    if (path == null || !isFile(path)) {
      reply.statusCode = HttpStatus.notFound;
      return;
    }
    final file = File(path.text);
    reply.headers.set(
      HttpHeaders.contentTypeHeader,
      _types[path.suffix.toLowerCase()] ?? 'application/octet-stream',
    );
    reply.contentLength = file.lengthSync();
    if (request.method == 'GET') await reply.addStream(file.openRead());
  } on IOException {
    // The browser went away, or the file did: nobody is left to tell.
  } finally {
    await reply.close().catchError((Object _) => null);
  }
}

/// The file behind the address [asked], or null for one outside `/apps/`.
PythonPath? _fileOf(PythonPath root, String asked) {
  if (!asked.startsWith('/apps/')) return null;
  final parts = <String>[];
  for (final raw in asked.substring('/apps/'.length).split('/')) {
    final String part;
    try {
      part = Uri.decodeComponent(raw);
      // A bad escape is an ArgumentError, bad UTF-8 a FormatException.
    } on Object {
      return null;
    }
    if (part.contains('/') || part.contains('\x00')) return null;
    if (part == '..') {
      if (parts.isNotEmpty) parts.removeLast();
    } else if (part.isNotEmpty && part != '.') {
      parts.add(part);
    }
  }
  return root / parts.join('/');
}

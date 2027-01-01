import 'dart:convert';
import 'dart:io';

import 'package:app_errors/app_errors.dart';
import 'package:http/http.dart' as http;

/// A Realtime Database in memory, served over HTTP.
///
/// The first part of a path names one of several [trees], so that two clients
/// can each have their own copy of the same data.
class FakeDatabase {
  FakeDatabase._(this._server) {
    _server.listen(_answer);
  }

  static Future<FakeDatabase> start() async =>
      FakeDatabase._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;

  /// The data by the name of its tree.
  final Map<String, Object?> trees = {};

  /// Every request by tree, with its query and body.
  final Map<String, List<String>> requests = {};

  /// What goes wrong: the answer to a tree's request of this number.
  final Map<int, ({int status, String body})> faults = {};

  /// The address of the tree [name].
  String url(String name) => 'http://127.0.0.1:${_server.port}/$name';

  /// A client of the tree [name].
  Rtdb client(String name) =>
      Rtdb(url(name), idToken: () async => 'tok', client: http.Client());

  Future<void> close() => _server.close(force: true);

  Future<void> _answer(HttpRequest request) async {
    final [tree, ...path] = request.uri.pathSegments;
    final body = await utf8.decodeStream(request);
    final log = requests[tree] ??= [];
    final fault = faults[log.length];
    log.add(
      '${request.method} ${path.join('/')}?${request.uri.query} '
      '${request.headers.contentType?.mimeType} $body',
    );
    request.response.headers.contentType = ContentType.json;
    if (fault != null) {
      request.response.statusCode = fault.status;
      request.response.write(fault.body);
    } else {
      final keys = [
        ...path.take(path.length - 1),
        path.last.substring(0, path.last.length - '.json'.length),
      ].where((key) => key.isNotEmpty).toList();
      if (request.method == 'PATCH') {
        final changes = jsonDecode(body) as Map<String, Object?>;
        for (final MapEntry(key: where, :value) in changes.entries) {
          if (value != null) throw StateError('only deletes are expected');
          _delete(tree, [...keys, ...where.split('/')]);
        }
      }
      final node = _at(tree, keys);
      request.response.write(
        jsonEncode(
          node is Map && request.uri.queryParameters['shallow'] == 'true'
              ? node.map((key, _) => MapEntry(key, true))
              : node,
        ),
      );
    }
    await request.response.close();
  }

  Object? _at(String tree, List<String> keys) {
    var node = trees[tree];
    for (final key in keys) {
      node = node is Map ? node[key] : null;
    }
    return node;
  }

  void _delete(String tree, List<String> keys) {
    final parent = _at(tree, keys.sublist(0, keys.length - 1));
    if (parent is Map) parent.remove(keys.last);
  }
}

/// The paths of a run below [root].
Paths pathsIn(Directory root, Directory sources) => Paths(
  state: File('${root.path}/ingest/state.json'),
  reports: Directory('${root.path}/reports'),
  spool: Directory('${root.path}/spool'),
  sources: sources,
);

/// Every line of every file below [root], after the name of its file.
List<String> linesIn(Directory root) => [
  for (final file
      in root.listSync(recursive: true).whereType<File>().toList()
        ..sort((a, b) => a.path.compareTo(b.path)))
    for (final line in file.readAsStringSync().split('\n'))
      '${file.path.substring(root.path.length + 1)}: $line',
];

/// Makes a checkout in [folder] with the origin [url], without the git
/// settings of this user.
void makeCheckout(Directory folder, String? url) {
  folder.createSync(recursive: true);
  void git(List<String> arguments) {
    final done = Process.runSync(
      'git',
      ['-C', folder.path, ...arguments],
      includeParentEnvironment: false,
      environment: {
        'PATH': Platform.environment['PATH']!,
        'HOME': folder.parent.path,
        'GIT_CONFIG_NOSYSTEM': '1',
      },
    );
    if (done.exitCode != 0) throw StateError('${done.stderr}');
  }

  git(['init', '-q']);
  if (url != null) git(['remote', 'add', 'origin', url]);
}

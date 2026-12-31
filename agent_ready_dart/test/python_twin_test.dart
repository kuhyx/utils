/// Runs the Python twin on the same sites, for as long as it exists.
@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:agent_ready/agent_ready.dart';
import 'package:test/test.dart';

import 'sites.dart';

const String _driver = '''
import json, sys
from agent_ready.check import main
for args in json.load(sys.stdin):
    try:
        code = main(args)
    except (ValueError, LookupError):
        code = "crash"
    print("exit", code, flush=True)
''';

final RegExp _token = RegExp('probe-[0-9a-f]{12}');

/// A tree joins texts that a stray tag cut in two, so counts differ by spaces.
final RegExp _length = RegExp(r'\(\d+ chars of text');
final RegExp _network = RegExp(r'undeterminable \(network\).*');
final RegExp _parserSays = RegExp(r'not XML: [^;\n]*');

/// Both word the errors of XML and of the network their own way, and the probe
/// is random.
List<String> _lines(String report) => report
    .replaceAll(_token, 'probe')
    .replaceAll(_parserSays, 'not XML')
    .replaceAll(_network, 'network')
    .replaceAll(_length, '(some chars of text')
    .trim()
    .split('\n');

Future<List<String>> _python(List<List<String>> runs) async {
  final process = await Process.start('python3', [
    '-c',
    _driver,
  ], workingDirectory: '..');
  final out = process.stdout.transform(utf8.decoder).join();
  final err = process.stderr.transform(utf8.decoder).join();
  process.stdin.write(jsonEncode(runs));
  await process.stdin.close();
  expect(await process.exitCode, 0, reason: await err);
  return _lines(await out);
}

Future<List<String>> _dart(List<List<String>> runs) async {
  final out = StringBuffer();
  for (final args in runs) {
    final code = await runAgentReady(args, out: out);
    out.writeln('exit $code');
  }
  return _lines(out.toString());
}

/// The reports as one list per site, so that a difference names its site.
List<List<String>> _bySite(List<String> lines) {
  final out = [<String>[]];
  for (final line in lines) {
    out.last.add(line);
    if (line.startsWith('exit ')) out.add([]);
  }
  return out;
}

/// Python crashes on a link with a bad host, on XML of an unknown encoding and,
/// live, on a path that is not ASCII.
/// Dart has an answer there, so those few sites are left out.
void _same(List<String> dart, List<String> python) {
  final (mine, theirs) = (_bySite(dart), _bySite(python));
  final bad = [
    for (var i = 0; i < theirs.length; i++)
      if (!theirs[i].contains('exit crash') &&
          (i >= mine.length || mine[i].join('\n') != theirs[i].join('\n')))
        i,
  ];
  final crashes = theirs.where((s) => s.contains('exit crash')).length;
  expect(crashes, lessThan(theirs.length / 20));
  printOnFailure('${bad.length} differ: ${bad.take(40)}');
  for (final i in bad.take(12)) {
    printOnFailure('site $i');
    final left = i < mine.length ? mine[i] : const <String>[];
    left
        .where((l) => !theirs[i].contains(l))
        .forEach((l) => printOnFailure('  dart   $l'));
    theirs[i]
        .where((l) => !left.contains(l))
        .forEach((l) => printOnFailure('  python $l'));
  }
  expect(bad, isEmpty);
  expect(mine.length, theirs.length);
}

void main() {
  test('3000 random build folders give the same report', () async {
    final tmp = Directory.systemTemp.createTempSync('agent_twin');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final random = Random(int.parse(Platform.environment['SEED'] ?? '12'));
    final runs = <List<String>>[];
    for (var i = 0; i < 3000; i++) {
      final root = Directory('${tmp.path}/$i')..createSync();
      writeSite(root, randomSite(random));
      runs.add([
        'dist',
        root.path,
        if (random.nextBool()) '--act',
        if (random.nextInt(5) == 0) '--min-text=300',
      ]);
    }
    _same(await _dart(runs), await _python(runs));
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('200 random live sites give the same report', () async {
    final random = Random(13);
    final runs = <List<String>>[];
    for (var i = 0; i < 200; i++) {
      final server = await _serve(random);
      addTearDown(() => server.close(force: true));
      runs.add([
        'url',
        'http://127.0.0.1:${server.port}/',
        if (random.nextBool()) '--act',
        if (random.nextInt(4) == 0) '--max-pages=1',
      ]);
    }
    _same(await _dart(runs), await _python(runs));
  }, timeout: const Timeout(Duration(minutes: 5)));
}

Future<HttpServer> _serve(Random random) async {
  final server = await HttpServer.bind('127.0.0.1', 0);
  final files = randomSite(random, 'http://127.0.0.1:${server.port}');
  const types = {
    'html': 'text/html; charset=utf-8', 'md': 'text/markdown', //
    'txt': 'text/plain', 'xml': 'application/xml', 'json': 'application/json',
  };
  const odd = ['text/html', 'TEXT/PLAIN ;x=1', 'image/svg+xml', ''];
  bool now(int one) => random.nextInt(one) == 0;
  final typeOf = {
    for (final name in files.keys)
      name: now(12)
          ? odd[random.nextInt(odd.length)]
          : types[name.split('.').last]!,
  };
  final (soft, moved, dead) = (now(8), now(3), now(15) ? 'llms.txt' : null);
  final blocked = now(6) ? 'GPTBot' : 'nobody';
  final challenge = now(2);
  final (link, mcp) = (now(2), random.nextInt(4));
  server.listen((request) async {
    final answer = request.response;
    final path = request.uri.path;
    final agent = request.headers.value('user-agent')!;
    var name = path.substring(1);
    if (name.isEmpty || name.endsWith('/')) name += 'index.html';
    if (name == dead) {
      (await answer.detachSocket(writeHeaders: false)).destroy();
      return;
    }
    if (path == '/mcp') {
      await utf8.decodeStream(request);
      answer.statusCode = const [401, 401, 302, 200][mcp];
      final extra = const {
        0: ('www-authenticate', 'Bearer'),
        2: ('location', '/about/'),
      }[mcp];
      if (extra case (final name, final value)) answer.headers.set(name, value);
      if (mcp == 3) answer.write('{"jsonrpc": "2.0", "result": {}}');
    } else if (agent.contains(blocked)) {
      answer
        ..statusCode = challenge ? 200 : 403
        ..write('<p>Just a Moment...</p>');
    } else if (moved && path == '/llms.txt') {
      answer.statusCode = 308;
      answer.headers.set('location', 'moved.txt');
    } else {
      if (name == 'moved.txt') name = 'llms.txt';
      if (soft && !files.containsKey(name)) name = 'index.html';
      final text = files[name];
      answer.statusCode = text == null ? 404 : 200;
      answer.headers.removeAll('content-type');
      if (typeOf[name] case final type? when type.isNotEmpty) {
        answer.headers.set('content-type', type);
      }
      if (link && path == '/') {
        answer.headers
          ..add('link', '</.well-known/ai-catalog.json>; rel=ai-catalog')
          ..add('link', '</index.md>;rel="alternate"; type="text/markdown"');
      }
      answer.add(utf8.encode(text ?? ''));
    }
    await answer.close();
  });
  return server;
}

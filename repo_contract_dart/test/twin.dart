/// Runs the Python twin and makes random input for both.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';

/// `SEED=n` gives other random cases.
Random seeded() => Random(int.parse(Platform.environment['SEED'] ?? '5'));

/// `TWIN_CASES=n` gives more of them.
int cases(int usual) =>
    int.parse(Platform.environment['TWIN_CASES'] ?? '$usual');

/// What the Python [driver] prints for [input], one JSON value per line.
Future<List<Object?>> python(
  String driver,
  Object? input, {
  Map<String, String> environment = const {},
}) async {
  final process = await Process.start(
    'python3',
    ['-c', driver],
    environment: {
      'PYTHONPATH': Directory('..').absolute.path,
      'PYTHONDONTWRITEBYTECODE': '1',
      ...environment,
    },
  );
  final out = process.stdout.transform(utf8.decoder).join();
  final err = process.stderr.transform(utf8.decoder).join();
  process.stdin.write(jsonEncode(input));
  await process.stdin.close();
  expect(await process.exitCode, 0, reason: await err);
  return const LineSplitter().convert(await out).map(jsonDecode).toList();
}

/// [value] as it looks after a trip through JSON.
Object? plain(Object? value) => jsonDecode(jsonEncode(value));

/// One of [items].
T pick<T>(Random random, List<T> items) => items[random.nextInt(items.length)];

final RegExp _token = RegExp(r'\w+|\s+|[^\w\s]', unicode: true);

final Expando<List<String>> _pools = Expando();

/// One of [texts], with up to [most] of its words dropped, doubled, swapped
/// for a word of any of them, or for one of [extra].
String mutated(
  Random random,
  List<String> texts, {
  List<String> extra = const [],
  int most = 6,
}) {
  final words = _token
      .allMatches(pick(random, texts))
      .map((match) => match[0]!)
      .toList();
  final pool = _pools[texts] ??= [
    for (final text in texts) ..._token.allMatches(text).map((m) => m[0]!),
  ];
  final often = 40 * extra.length / (40 * extra.length + pool.length);
  String other() => pick(random, random.nextDouble() < often ? extra : pool);
  for (var n = random.nextInt(most + 1); n > 0 && words.isNotEmpty; n--) {
    final at = random.nextInt(words.length);
    switch (random.nextInt(4)) {
      case 0:
        words.removeAt(at);
      case 1:
        words.insert(at, words[at]);
      case 2:
        words[at] = other();
      default:
        words.insert(at, other());
    }
  }
  return words.join();
}

/// A folder that is gone after the test.
Directory scratch() {
  final folder = Directory.systemTemp.createTempSync('repo_contract_twin');
  addTearDown(() => folder.deleteSync(recursive: true));
  return folder;
}

/// Writes [body] to [name] under [root]; `\x01x` first makes it executable.
void put(String root, String name, String body) {
  final file = File('$root/$name')..parent.createSync(recursive: true);
  final runs = body.startsWith('\x01');
  file.writeAsStringSync(runs ? body.substring(1) : body);
  if (runs) Process.runSync('chmod', ['755', file.path]);
}

/// Repos under [root], each with some of [files]: a name and its bodies.
List<PythonPath> randomRepos(
  Random random,
  Directory root,
  int count,
  Map<String, List<String>> files, {
  double chance = 0.3,
}) => [
  for (var i = 0; i < count; i++)
    () {
      final repo = '${root.path}/r$i';
      Directory(repo).createSync();
      for (final MapEntry(:key, :value) in files.entries) {
        if (random.nextDouble() < chance) put(repo, key, pick(random, value));
      }
      return PythonPath(repo);
    }(),
];

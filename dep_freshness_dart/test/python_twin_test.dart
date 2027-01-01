/// Runs the Python twin on the same repos, for as long as it exists.
@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dep_freshness/src/discover.dart';
import 'package:dep_freshness/src/models.dart';
import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';

import 'manifests.dart';

const String _parse = '''
import json, sys
from pathlib import Path
from dep_freshness.discover import parse_manifest
for name in json.load(sys.stdin):
    try:
        rows = [[d.ecosystem, d.name, d.constraint, d.line, d.pinned, d.locked,
          d.caret_ok, d.override, d.peer] for d in parse_manifest(Path(name))]
    except Exception as error:
        rows = "crash " + repr(error)
    print(json.dumps(rows))
''';

const String _gate = '''
import contextlib, io, json, os, sys
from dep_freshness.check import main
for folder, env, args in json.load(sys.stdin):
    os.chdir(folder)
    os.environ.update(env)
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        try:
            code = main(args)
        except Exception as error:
            code = "crash " + repr(error)
    print(json.dumps([code, out.getvalue(), err.getvalue()]))
''';

int get _seed => int.parse(Platform.environment['SEED'] ?? '5');
int _runs(int usual) =>
    int.parse(Platform.environment['TWIN_CASES'] ?? '$usual');

Future<List<Object?>> _python(String driver, Object? input) async {
  final process = await Process.start(
    'python3',
    ['-c', driver],
    environment: {'PYTHONPATH': Directory('..').absolute.path},
  );
  final out = process.stdout.transform(utf8.decoder).join();
  final err = process.stderr.transform(utf8.decoder).join();
  process.stdin.write(jsonEncode(input));
  await process.stdin.close();
  expect(await process.exitCode, 0, reason: await err);
  return const LineSplitter().convert(await out).map(jsonDecode).toList();
}

/// Writes one random repo to [folder] and gives the paths of its files.
List<String> _write(String folder, Map<String, String> files) => [
  for (final MapEntry(:key, :value) in files.entries)
    (File('$folder/$key')
          ..parent.createSync(recursive: true)
          ..writeAsStringSync(value))
        .path,
];

/// Does [work] on all of [items], one for each processor at a time; the answers
/// are in the order of the items.
Future<List<R>> _sideBySide<T, R>(
  List<T> items,
  Future<R> Function(T) work,
) async {
  final answers = List<R?>.filled(items.length, null);
  var next = 0;
  Future<void> worker() async {
    while (next < items.length) {
      final i = next++;
      answers[i] = await work(items[i]);
    }
  }

  await Future.wait([
    for (var i = 0; i < Platform.numberOfProcessors; i++) worker(),
  ]);
  return answers.cast<R>();
}

List<String> _lines(Object? run) => '$run'.split('\n');

/// Fails with the first few of the [mine] that are not as in [theirs]. A run
/// that Python crashes on is left out; there may only be a few.
void _same(List<Object?> mine, List<Object?> theirs, String Function(int) at) {
  expect(mine.length, theirs.length);
  bool crash(Object? one) => '$one'.replaceFirst('[', '').startsWith('crash ');
  final bad = [
    for (final (i, one) in theirs.indexed)
      if (!crash(one) && jsonEncode(one) != jsonEncode(mine[i])) i,
  ];
  final crashes = theirs.where(crash).toList();
  printOnFailure('${crashes.length} crashes: ${crashes.take(5).join('\n')}');
  printOnFailure('${bad.length} of ${mine.length} differ');
  for (final i in bad.take(5)) {
    final (left, right) = (_lines(mine[i]), _lines(theirs[i]));
    printOnFailure(
      [
        at(i),
        for (final l in left)
          if (!right.contains(l)) '  dart   $l',
        for (final l in right)
          if (!left.contains(l)) '  python $l',
      ].join('\n'),
    );
  }
  expect(bad, isEmpty);
  expect(crashes.length, lessThan(theirs.length / 20));
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('dep_twin'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('the manifests of 3000 random repos are read alike', () async {
    final source = Manifests(Random(_seed));
    final paths = [
      for (var i = 0; i < _runs(3000); i++)
        ..._write('${tmp.path}/$i', source.repo()),
    ];
    final mine = [
      for (final path in paths)
        [
          for (final d in parseManifest(PythonPath(path)))
            [
              d.ecosystem, d.name, d.constraint, d.line, d.pinned, d.locked, //
              d.caretOk, d.override, d.peer,
            ],
        ],
    ];
    _same(
      mine,
      await _python(_parse, paths),
      (i) => '${paths[i]}\n${File(paths[i]).readAsStringSync()}',
    );
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('the gate gives 400 random repos the same report', () async {
    final exe = '${tmp.path}/gate';
    final built = await Process.run('dart', [
      'compile', 'exe', 'bin/check_dependency_freshness.dart', '-o', exe, //
    ]);
    expect(built.exitCode, 0, reason: '${built.stderr}');
    final random = Random(_seed);
    final source = Manifests(random);
    final runs = <(String, Map<String, String>, List<String>)>[];
    for (var i = 0; i < _runs(400); i++) {
      final root = Directory('${tmp.path}/$i')..createSync();
      final paths = _write(root.path, source.repo());
      if (source.now(3)) {
        File('${root.path}/.gitignore').writeAsStringSync(
          source.pick(['app/\n', 'ż ó/\n', 'package.json\n', '*\n']),
        );
      }
      final deps = paths.map(PythonPath.new).expand(parseManifest).toList();
      final home = '${tmp.path}/home$i';
      _write(home, {
        'registry.json': _cache(source, deps),
        'shared.yaml': source.now(2) ? '' : _allowlist(source, deps),
        if (source.now(2))
          '../$i/dependency-freshness.allowlist.yaml': _allowlist(source, deps),
      });
      final names = [for (final p in paths) p.substring(root.path.length + 1)];
      runs.add((
        root.path,
        {
          'DEP_FRESHNESS_CACHE': home,
          'DEP_FRESHNESS_SHARED_ALLOWLIST': '$home/shared.yaml',
        },
        [
          '--offline',
          if (names.isEmpty || !source.now(3)) '--all' else ...names,
          if (source.now(2)) '--strict',
          if (source.now(4)) '--json',
          if (source.now(9)) '--exceptions-only',
        ],
      ));
    }
    // Neither writes the cache: with --offline there is nothing new.
    final mine = await _sideBySide(runs, (one) async {
      final (folder, env, args) = one;
      final git = await Process.run('git', ['init', '-q', folder]);
      expect(git.exitCode, 0, reason: '${git.stderr}');
      final run = await Process.run(
        exe,
        args,
        workingDirectory: folder,
        environment: env,
      );
      return <Object?>[run.exitCode, run.stdout, run.stderr];
    });
    final theirs = await _python(_gate, [
      for (final (folder, env, args) in runs) [folder, env, args],
    ]);
    final codes = <Object?, int>{};
    for (final one in theirs.cast<List<Object?>>()) {
      codes.update(one.first, (n) => n + 1, ifAbsent: () => 1);
    }
    printOnFailure('exit codes: $codes');
    _same(
      mine.map(_ordered).toList(),
      theirs.map(_ordered).toList(),
      (i) => '${runs[i]}',
    );
    expect(codes.keys, containsAll([0, 1, 2, 3]));
  }, timeout: const Timeout(Duration(minutes: 5)));
}

/// The lookups that failed come from a set in Python: any order, and only the
/// first five are shown.
Object? _ordered(Object? run) {
  final [code, out, raw] = run! as List<Object?>;
  // Each YAML reader has its own words for an error.
  final err = '$raw'.replaceFirst(
    RegExp(r'unreadable \(.*\)\n', dotAll: true),
    'unreadable\n',
  );
  final lines = err.split('\n');
  final start = lines.indexWhere((l) => l.startsWith('DEGRADED:')) + 1;
  if (start == 0) return [code, out, err];
  var end = start;
  while (lines[end].startsWith('  ')) {
    end++;
  }
  final shown = lines.sublist(start, end)..sort();
  lines.replaceRange(start, end, end - start < 5 ? shown : ['${shown.length}']);
  return [code, out, lines.join('\n')];
}

String _cache(Manifests source, List<Dep> deps) {
  final now = DateTime.now().millisecondsSinceEpoch / 1000;
  return jsonEncode({
    for (final dep in deps)
      if (!source.now(8))
        '${dep.ecosystem}/${dep.name}': {
          'version': source.now(9)
              ? null
              : source.pick([dep.pinned ?? '1.0.0', '2.1.0', '3.0.0', '0.1.0']),
          'fetched_at': source.now(3) ? now - 90000 : now - 5,
        },
  });
}

String _allowlist(Manifests source, List<Dep> deps) {
  if (deps.isEmpty || source.now(9)) {
    return source.pick([
      '',
      'exceptions:\n',
      'exceptions: []\n',
      'a: [\n',
      '3',
    ]);
  }
  final day = DateTime.now().add(
    Duration(days: source.pick([-3, 0, 1, 30, 89, 90, 91, 200])),
  );
  final fields = [
    for (var i = source.random.nextInt(3); i >= 0; i--)
      () {
        final dep = source.pick(deps);
        final kind = source.random.nextInt(4);
        return {
          'ecosystem': dep.ecosystem,
          'package': dep.name,
          'pinned': source.now(4) ? '9.9.9' : dep.pinned ?? dep.constraint,
          'reason': 'a reason that is long enough to be one',
          'blocked_by': switch (kind) {
            0 => 'transitive:${source.pick(deps).name}@1.0.0',
            1 => 'upstream:kuhyx/utils',
            _ => 'we wait for the next release',
          },
          if (kind > 1 || source.now(5))
            'expires': day.toIso8601String().substring(0, 10),
          if (source.now(3)) 'latest_known': '3.0.0',
        }..removeWhere((_, _) => source.now(60));
      }(),
  ];
  // A date without quotes is a date in YAML, not a text.
  String text(MapEntry<String, String> e) =>
      e.key == 'expires' && source.now(2) ? e.value : jsonEncode(e.value);
  return [
    'exceptions:\n',
    for (final field in fields)
      for (final (i, e) in field.entries.indexed)
        '${i == 0 ? '  - ' : '    '}${e.key}: ${text(e)}\n',
  ].join();
}

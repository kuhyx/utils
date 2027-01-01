/// Gives the same builds to the live Python twin, for as long as it exists:
/// same pages, same refusals, same keys, same content of an Android app.
@TestOn('linux')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:site_app/src/android.dart';
import 'package:site_app/src/files.dart';
import 'package:site_app/src/fold.dart';
import 'package:site_app/src/place.dart';
import 'package:site_app/src/reuse.dart';
import 'package:site_app/src/scan.dart';
import 'package:site_app/src/stage.dart';
import 'package:test/test.dart';

import 'support.dart';

/// The Python twin, one call at a time.
class Python {
  Python._(this._process)
    : _lines = StreamIterator(
        _process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      );

  static Future<Python> start(String home) async {
    final process = await Process.start(
      'python3',
      ['test/twin_driver.py'],
      environment: {
        'PYTHONPATH': Directory.current.parent.path,
        'PYTHONDONTWRITEBYTECODE': '1',
        'HOME': home,
      },
    );
    unawaited(stderr.addStream(process.stderr));
    return Python._(process);
  }

  final Process _process;
  final StreamIterator<String> _lines;

  Future<Object?> call(String op, Map<String, Object?> args) async {
    _process.stdin.writeln(jsonEncode({'op': op, ...args}));
    if (!await _lines.moveNext()) throw StateError('the Python twin ended');
    return jsonDecode(_lines.current);
  }

  Future<void> stop() async {
    await _process.stdin.close();
    await _process.exitCode;
  }
}

void main() {
  final seed = int.parse(Platform.environment['SEED'] ?? '1');
  final rounds = int.parse(Platform.environment['ROUNDS'] ?? '25');
  late Directory temp;
  late Python python;
  late Place place;

  setUpAll(() async {
    temp = Directory.systemTemp.createTempSync('site-twin-');
    final home = '${temp.path}/home';
    Directory(home).createSync();
    python = await Python.start(home);
    place = Place({
      ...Platform.environment,
      'HOME': home,
      'SITE_APPS_DIR': '${temp.path}/live',
      'SITE_APP_UTILS': Directory.current.parent.path,
    });
  });
  tearDownAll(() async {
    await python.stop();
    temp.deleteSync(recursive: true);
  });

  test(
    'random builds are staged, scanned, folded and laid out alike',
    () async {
      putPyodide(place.shared);
      for (var round = 0; round < rounds; round++) {
        final fuzz = Fuzz(seed * 1000 + round);
        final name = fuzz.pick(['demo', 'my-app']);
        final work = PythonPath('${temp.path}/r$round');
        final dist = work / 'dist';
        fuzz.build(dist, name);
        final why = 'seed $seed, round $round';
        expect(
          [for (final hit in scanTree(dist, const [])) '$hit'],
          await python.call('scan', {'root': dist.text}),
          reason: why,
        );

        final app = appOf(name, label: 'Żółw');
        // The same path for both: a refusal names it.
        final into = work / 'into';
        Directory(into.text).createSync();
        final theirs = await python.call('stage', {
          'dist': dist.text,
          'into': into.text,
          'name': name,
        });
        final theirTree = treeOf(into);
        dropTree(into);
        Directory(into.text).createSync();
        List<Object?> ours;
        try {
          final root = await stage(place, dist, app, into);
          ours = [true, await foldPages(root, name)];
        } on Refused catch (error) {
          ours = [false, '$error'];
        }
        expect(ours, theirs, reason: why);
        if (ours.first != true) continue;
        expect(treeOf(into), theirTree, reason: why);

        Link((into / 'shared').text).createSync(place.shared.text);
        final (mine, his) = (work / 'assets', work / 'python');
        final packed = await python.call('pack', {
          'root': (into / name).text, 'into': his.text, 'repo': work.text, //
          'name': name, 'label': 'Żółw',
        });
        final pack = AndroidPack(place, work, app, app.android!);
        List<Object?> own;
        try {
          await pack.layOut(into / name, mine);
          own = [true, pack.digest(into / name)];
        } on Refused catch (error) {
          own = [false, '$error'];
        }
        expect(own, packed, reason: why);
        if (own.first == true) {
          expect(treeOf(mine), treeOf(his), reason: why);
        }
        dropTree(work);
      }
    },
    timeout: const Timeout(Duration(minutes: 20)),
  );

  test('the key of a build is the same and sees what a build reads', () async {
    final repo = PythonPath('${temp.path}/repo');
    Future<void> git(List<String> arguments) async {
      final done = await Process.run('git', [
        '-C', repo.text, '-c', 'user.name=a', '-c', 'user.email=a@b.c', //
        ...arguments,
      ]);
      expect(done.exitCode, 0, reason: '${done.stderr}');
    }

    void put(String path, String text) {
      File('${repo.text}/$path')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(text);
    }

    Future<String> key([String build = 'true']) async {
      final ours = await buildKey(place, repo, appOf('demo', build: build));
      expect(
        ours,
        await python.call('key', {
          'repo': repo.text,
          'name': 'demo',
          'build': build,
        }),
      );
      return ours;
    }

    Directory(repo.text).createSync();
    expect(await key(), '', reason: 'no git repo');
    await git(['init', '-q']);
    put('a żółw.js', 'a');
    final first = await key();
    expect(first, isNotEmpty);
    expect(await key('make'), isNot(first));
    await git(['add', '-A']);
    await git(['commit', '-qm', 'a']);
    expect(await key(), first, reason: 'a commit of the same content');
    put('a żółw.js', 'b');
    expect(await key(), isNot(first));

    put('app/pubspec.yaml', 'name: a\nversion: 1.0.0\nassets: [USED.md]\n');
    put('app/lib/main.dart', 'void main() {}');
    put('app/USED.md', 'a');
    final flutter = await key();
    put('app/test/a_test.dart', 'a');
    put('app/README.md', 'a');
    put('app/pubspec.yaml', 'name: a\nversion: 1.0.1\nassets: [USED.md]\n');
    expect(await key(), flutter, reason: 'a web build reads none of it');
    put('app/USED.md', 'b');
    expect(await key(), isNot(flutter));
  });
}

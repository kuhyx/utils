/// Runs the Python twin on the same random Flutter apps, for as long as it
/// exists.
@TestOn('linux')
library;

import 'dart:io';
import 'dart:math';

import 'package:repo_contract/src/launcher.dart';
import 'package:repo_contract/src/launcher_label.dart';
import 'package:test/test.dart';

import 'samples.dart';
import 'twin.dart';

const String _names = '''
import json, sys
from repo_contract.launcher_label import label_problems as l
for name in json.load(sys.stdin):
    print(json.dumps([l(name), l(name, words=True)]))
''';

const String _launcher = '''
import json, sys
from pathlib import Path
from repo_contract import launcher
for name in json.load(sys.stdin):
    try:
        print(json.dumps(launcher.problems(Path(name))))
    except Exception as error:
        print(json.dumps(["crash " + repr(error)]))
''';

const _pubspec = 'name: demo\ndependencies:\n  flutter:\n    sdk: flutter\n';
const _plugin = '${_pubspec}flutter: # x\n  plugin:\n    platforms:\n';
const _name =
    '<resources>\n<string name="other">x</string>\n'
    '<string name="name">De<b>mo</b><!-- no --></string></resources>';

Map<String, List<String>> _files(Random random) {
  String xml() => mutated(random, manifestSamples, most: 2);
  String gradle() => mutated(random, gradleSamples, extra: gradleBits, most: 3);
  return {
    for (final app in ['', 'app/', 'build/x/'])
      for (final MapEntry(:key, :value) in {
        'pubspec.yaml': [_pubspec, _pubspec, _pubspec, _plugin, 'name: x\n'],
        'android/app/src/main/AndroidManifest.xml': [xml(), xml(), ''],
        'android/app/src/sandbox/AndroidManifest.xml': [xml(), xml()],
        'android/app/src/debug/AndroidManifest.xml': [xml(), xml()],
        'android/app/build.gradle': [gradle(), gradle()],
        'android/app/build.gradle.kts': [gradle(), gradle()],
        'android/app/src/main/res/values/strings.xml': [_name, '<a/>', '<a>'],
        'web/index.html': ['x'],
        'assets/icon/icon_foreground.png': ['x'],
        'repo-contract.toml': [
          '[launcher_icon]\nskip = "why"', '[launcher_icon]\nskip = " "', //
          '[launcher_icon]\nskip = "why"', 'launcher_icon = 3',
          '[launcher]\nskip = "old"', '[launcher]\nb = 1\na = 2', '[other]',
          '[launcher_icon]\nskip = "why"',
        ],
      }.entries)
        '$app$key': value,
    'x.desktop': [
      '[Desktop Entry]\nName=Sick days\nName[pl]=x\n[Desktop Action a]\nName=y',
      '[Desktop Entry]\nExec=a\n',
      'Name=a\n[Desktop Entry] \nName= my_App \n',
    ],
  };
}

void main() {
  test('names are judged alike', () async {
    final random = seeded();
    const parts = [
      'Demo', 'demo', ' ', '_', 'App', 'W', 'WWWW', 'ż', 'Ż', '📱', "'", '"', //
      '\n', 'i', 'ǅ', '1',
    ];
    final names = [
      '',
      for (var i = 0; i < cases(2000); i++)
        [for (var n = random.nextInt(5); n >= 0; n--) pick(random, parts)] //
            .join(),
    ];
    final theirs = await python(_names, names);
    for (final (i, name) in names.indexed) {
      expect(
        [labelProblems(name), labelProblems(name, words: true)],
        theirs[i],
        reason: name,
      );
    }
  });

  test('random Flutter repos are judged alike', () async {
    final random = seeded();
    final root = scratch();
    final repos = [
      for (var i = 0; i < cases(250); i++)
        ...randomRepos(
          random,
          Directory('${root.path}/$i')..createSync(),
          1,
          _files(random),
          chance: 0.75,
        ),
    ];
    for (final repo in repos) {
      if (random.nextInt(8) == 0) continue;
      Process.runSync('git', ['init', '-q', repo.text]);
      Process.runSync('git', ['-C', repo.text, 'add', '-A']);
    }
    final theirs = await python(_launcher, [for (final r in repos) r.text]);
    // The words of the XML reader differ.
    String rough(Object? problem) => '$problem'.replaceFirst(
      RegExp(r'is not valid XML: .*?(?=; cannot|$)', dotAll: true),
      'is not valid XML',
    );
    var seen = 0;
    for (final (i, repo) in repos.indexed) {
      final mine = launcherProblems(repo).map(rough).toList();
      final other = (theirs[i]! as List).map(rough).toList();
      seen += mine.length;
      expect(mine, other, reason: repo.text);
    }
    expect(seen, greaterThan(repos.length));
  }, timeout: const Timeout(Duration(minutes: 5)));
}

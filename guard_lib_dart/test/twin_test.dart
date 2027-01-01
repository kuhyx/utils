/// Runs the shell guardctl and the compiled Dart one through the same random
/// stories: the same words, codes, files, log, and order of calls.
@TestOn('linux')
@Timeout(Duration(minutes: 20))
library;

import 'dart:io';
import 'dart:math';

import 'package:test/test.dart';

import 'support.dart';

/// `SEED=n` gives other random stories, `ROUNDS=n` more of them.
final int _seed = int.parse(Platform.environment['SEED'] ?? '1');
final int _rounds = int.parse(Platform.environment['ROUNDS'] ?? '60');

const int _side = 6;

const Map<String, String> _plugins = {
  'empty': '# nothing\n',
  'good': r'''
pre_action() { log_hook "pre $name $TARGET"; echo "pre"; }
validate() { grep -q good "$1"; }
emergency_fix() { chattr -i "$TARGET"; echo good >"$TARGET"; }
post_restore_action() { log_hook "post $CANONICAL $BIND_MOUNT <$ALSO_WATCH>"; }
''',
  'never': 'validate() { echo no >&2; return 1; }\n',
  'bad-pre': 'pre_action() { echo before; false; echo after; }\n',
  'bad-fix': 'validate() { return 7; }\nemergency_fix() { return 4; }\n',
  'bad-post': 'validate() { false; }\npost_restore_action() { return 9; }\n',
  'dies': 'validate() { die "no more"; }\n',
  'exits': 'validate() { exit 3; }\n',
  'unset':
      r'validate() { [[ "$nothing_here" == x ]]; }'
      '\n',
  'broken': 'echo top\nfalse\n',
};

const Map<String, String> _editors = {
  'keep': 'exit 0',
  'good': r'echo "good edit" >"$1"',
  'other': r'echo "an edit" >"$1"',
  'words': r'echo "$1 good" >"$2"',
  'reads': r'cat >"$1"',
  'deletes': r'rm "$1"',
  'fails': r'echo "half an edit" >"$1"; exit 3',
};

/// One step: what happens to the files before, and the call.
typedef _Step = ({
  String about,
  void Function(World world) before,
  List<String> args,
  bool root,
  String input,
  Map<String, String> environment,
});

T _pick<T>(Random random, List<T> items) => items[random.nextInt(items.length)];

const List<String> _texts = ['good', 'bad', 'good\nand more\n', ''];

/// A change that someone else makes.
(String, void Function(World)) _change(Random random) {
  final text = _pick(random, _texts);
  void gone(World world, String path) {
    if (world.file(path).existsSync()) world.file(path).deleteSync();
  }

  final locks = [
    '{"until": 99999999999}',
    '{"until": 5}',
    '{"until": "99999999999"}',
    '{"until": null}',
    '{"until": 1.5}',
    '{}',
    '{"until": ',
    '[]',
    '',
  ];
  final lock = _pick(random, locks);
  return switch (random.nextInt(14)) {
    0 || 1 || 2 => ('target=$text', (world) => world.write('t/file', text)),
    3 => ('no target', (world) => gone(world, 't/file')),
    4 => ('canonical=$text', (world) => world.write('etc/canonical/a', text)),
    5 => ('no canonical', (world) => gone(world, 'etc/canonical/a')),
    6 => ('lock=$lock', (world) => world.write('t/lock.json', lock)),
    7 => ('no lock', (world) => gone(world, 't/lock.json')),
    8 => ('no plugin', (world) => gone(world, 'plugins/good')),
    9 when random.nextInt(3) == 0 => (
      'conf without target',
      (world) => world.write('etc/targets/a.conf', 'BIND_MOUNT=yes\n'),
    ),
    9 when random.nextBool() => (
      'conf with a variable',
      (world) => world.write(
        'etc/targets/a.conf',
        'WHERE="@/t"\nTARGET="\$WHERE/file"\n',
      ),
    ),
    9 => (
      'broken conf',
      (world) => world.write('etc/targets/a.conf', 'false\nTARGET="@/t/file"'),
    ),
    _ => ('', (_) {}),
  };
}

List<String> _call(Random random) {
  final name = random.nextInt(12) == 0
      ? _pick(random, ['b', 'no/name', '', 'p-lock', 'a b'])
      : 'a';
  final block = random.nextInt(12) == 0 ? _pick(random, ['q', r'$x', '']) : 'p';
  final also = random.nextInt(3);
  return switch (random.nextInt(26)) {
    < 5 => [
      ...['file-guard', 'install', name],
      if (random.nextInt(15) != 0) ...[
        '--target',
        _pick(random, ['@/t/file', '@/t/../t/file', 't/file', '@/t/none']),
      ],
      if (random.nextInt(4) == 0) '--bind-mount',
      if (random.nextInt(5) == 0) ...['--canonical', '@/kept/deep/a'],
      if (random.nextBool()) ...[
        '--plugin',
        '@/plugins/${_pick(random, _plugins.keys.toList())}',
      ],
      for (var i = 0; i < also; i++) ...['--also-watch', '@/t/also$i'],
      if (random.nextInt(20) == 0) '--what',
    ],
    < 10 => ['file-guard', 'enforce', name],
    < 13 => ['file-guard', 'unlock', name],
    13 => ['file-guard', 'pacman-unlock', name],
    14 => ['file-guard', 'pacman-relock', name],
    15 => ['file-guard', 'sync', name],
    16 => [
      ...['file-guard', 'uninstall', name],
      if (random.nextInt(3) == 0) '--keep-canonical',
      if (random.nextInt(9) == 0) '--what',
    ],
    17 => ['file-guard', 'status', name],
    18 => [
      'file-guard',
      _pick(random, ['canonical-path', 'bind-mount']),
      name,
    ],
    < 21 => [
      ...['package-block', 'start', block],
      if (random.nextInt(15) != 0) ...['--package', 'steam'],
      if (random.nextInt(15) != 0) ...['--lock-file', '@/t/lock.json'],
      '--days',
      _pick(random, ['1', '30', '0', 'x', '-1', '']),
      if (random.nextInt(4) == 0) '--bind-mount',
      if (random.nextInt(20) == 0) '--what',
    ],
    21 || 22 => ['package-block', 'check', block],
    23 => ['package-block', 'status', block],
    24 => ['package-block', 'end', block],
    _ => _pick(random, [
      <String>[],
      ['-h'],
      ['--help'],
      ['what'],
      ['file-guard', 'what'],
      ['package-block', 'what', 'x'],
    ]),
  };
}

_Step _step(Random random, {required bool first}) {
  final (about, before) = first ? ('', (World _) {}) : _change(random);
  final args = first && random.nextInt(8) != 0
      ? [
          ...['file-guard', 'install', 'a', '--target', '@/t/file'],
          if (random.nextInt(3) == 0) '--bind-mount',
          if (random.nextInt(3) != 0) ...[
            '--plugin',
            '@/plugins/${random.nextBool() ? 'good' : _pick(random, _plugins.keys.toList())}',
          ],
        ]
      : _call(random);
  final editor = _pick(random, _editors.keys.toList());
  final environment = {
    'EDITOR': '@/editors/$editor${editor == 'words' ? '  two' : ''}',
    if (random.nextBool()) 'SUDO_USER': 'kuhy',
    if (random.nextInt(4) == 0) 'ACTIVE': _pick(random, ['', 'inactive']),
    if (random.nextInt(5) == 0) ...{
      'FAIL': _pick(random, [
        r'^chattr \+i',
        '^chattr -i',
        '^cp .*canonical',
        '^cp ',
        '^mount --bind',
        '^mount -o',
        '^umount',
        '^mountpoint',
        '^systemctl daemon',
        '^systemctl (enable|start)',
        '^systemctl (stop|disable)',
        '^sleep',
        '^lsattr',
        '^whoami',
      ]),
      'FAIL_CODE': _pick(random, ['1', '5', '32']),
    },
  };
  final input = _pick(random, [
    ...['a reason\n', '  a reason \ngood\nfor the editor', 'why\ngood\n'],
    ...['a reason\n', '\n', ' \t \n', '', 'no line end'],
  ]);
  final root = random.nextInt(15) != 0;
  return (
    about: [about, args, environment, input, 'root=$root'].join(' | '),
    before: before,
    args: args,
    root: root,
    input: input,
    environment: environment,
  );
}

void _fill(World world) {
  world.write('t/file', 'good\n');
  for (final MapEntry(:key, :value) in _plugins.entries) {
    world.write('plugins/$key', value);
  }
  for (final MapEntry(:key, :value) in _editors.entries) {
    world.write('editors/$key', '#!/bin/bash\n$value\n');
  }
  Process.runSync('chmod', [
    '+x',
    for (final key in _editors.keys) '${world.home}/editors/$key',
  ]);
}

/// The calls that worked, by command: a story of errors alone proves little.
final Map<String, int> _worked = {};

Future<void> _story(int seed, Directory folder, String exe) async {
  final random = Random(seed);
  final worlds = [
    World('${folder.path}/s$seed'),
    World('${folder.path}/d$seed', exe: exe),
  ]..forEach(_fill);
  final story = <String>[];
  for (var i = 0, steps = 3 + random.nextInt(6); i < steps; i++) {
    final step = _step(random, first: i == 0);
    story.add(step.about);
    final results = await Future.wait([
      for (final world in worlds)
        () async {
          step.before(world);
          return await world.run(
            step.args,
            root: step.root,
            input: step.input,
            environment: step.environment,
          );
        }(),
    ]);
    final [shell, dart] = results;
    final why = 'SEED=$seed\n${story.join('\n')}';
    expect(dart.calls, shell.calls, reason: why);
    expect(dart.out, shell.out, reason: why);
    expect(dart.err, shell.err, reason: why);
    expect(dart.code, shell.code, reason: '$why\n${dart.err}');
    expect(worlds.last.files(), worlds.first.files(), reason: why);
    if (shell.code == 0) {
      final key = step.args.take(2).join(' ');
      _worked[key] = (_worked[key] ?? 0) + 1;
    }
  }
  for (final world in worlds) {
    Directory(world.home).deleteSync(recursive: true);
  }
}

void main() {
  late Directory folder;
  late String exe;
  setUpAll(() async {
    folder = Directory.systemTemp.createTempSync('guard-lib-twin');
    exe = await compile(folder);
  });
  tearDownAll(() => folder.deleteSync(recursive: true));

  test('$_rounds random stories from seed $_seed', () async {
    for (var i = 0; i < _rounds; i += _side) {
      await Future.wait([
        for (var j = i; j < min(i + _side, _rounds); j++)
          _story(_seed * 100000 + j, folder, exe),
      ]);
    }
    printOnFailure('$_worked');
    // Only a long run is sure to reach them all.
    if (_rounds >= 60) {
      for (final command in ['install', 'enforce', 'unlock', 'uninstall']) {
        expect(_worked['file-guard $command'], isNotNull, reason: '$_worked');
      }
    }
    if (Platform.environment['ROUNDS'] != null) {
      // For the one who asks for more rounds.
      // ignore: avoid_print
      print(_worked);
    }
  });
}

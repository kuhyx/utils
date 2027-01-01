/// Gives the same gateways, files and questions to the live Python twin, for
/// as long as it exists: same answers, requests, docker commands and files.
@TestOn('linux')
@Timeout(Duration(minutes: 20))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:omniroute_offload/omniroute_offload.dart';
import 'package:python_compat/lock.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Random gateways, the same for a seed.
class Fuzz {
  Fuzz(int seed) : random = Random(seed);

  final Random random;

  T pick<T>(List<T> from) => from[random.nextInt(from.length)];
  bool chance(int percent) => random.nextInt(100) < percent;
  List<T> some<T>(int most, T Function() make) => [
    for (var i = random.nextInt(most + 1); i > 0; i--) make(),
  ];

  static const List<String> names = ['kilo', 'groq', 'nous', 'żar'];
  String model() => '${pick(names)}/${pick(['a', 'b', 'c/d'])}';

  /// A time up to two hours from [at], as OmniRoute writes it.
  String stamp(DateTime at) {
    final then = at.add(Duration(minutes: random.nextInt(240) - 120));
    final text = then.toUtc().toIso8601String();
    return pick([text, text.replaceFirst('Z', '+00:00')]);
  }

  Map<String, Object?> connection(DateTime at, int id) => {
    'id': 'id$id',
    if (chance(97)) 'provider': pick(names),
    if (chance(95)) 'isActive': pick([true, true, true, true, 1, 0, false]),
    if (chance(80))
      'testStatus': pick(['active', 'active', 'error', 'expired', null]),
    if (chance(20)) 'lastErrorType': pick(['unauthorized', 'timeout', null]),
    if (chance(40)) 'lastErrorAt': pick([stamp(at), '', null]),
    if (chance(30)) 'rateLimitedUntil': pick([stamp(at), stamp(at), 'x', null]),
    if (chance(30))
      'providerSpecificData': pick<Object?>([
        null,
        <String, Object?>{},
        {'apiKeyHealth': null},
        {
          'apiKeyHealth': {
            for (final key in some(2, () => pick(['k', 'l'])))
              key: pick<Object?>([
                {
                  'status': pick(['invalid', 'valid']),
                  'lastSuccess': pick([stamp(at), null]),
                  'cooldownUntil': pick([stamp(at), null]),
                },
                3,
              ]),
          },
        },
      ]),
  };

  /// [list], bare or in an object under [key].
  Object? wrapped(String key, List<Object?> list) =>
      chance(50) ? list : {key: list};

  Object? combos() => wrapped('combos', [
    if (chance(30)) {'id': 'c0', 'name': 'other', 'models': <Object?>[]},
    if (chance(85))
      {
        'id': pick(['c1', 7]),
        'name': comboName,
        if (chance(95))
          'models': some<Object?>(
            5,
            () => chance(5)
                ? 'text'
                : {
                    'model': model(),
                    if (chance(20)) 'providerId': pick([...names, '', null]),
                  },
          ),
        if (chance(80))
          'config': pick<Object?>([
            hedging,
            {...hedging, 'mine': 'ż'},
            {...hedging, 'hedgeDelayMs': 1},
            <String, Object?>{},
            null,
          ]),
      },
  ]);

  Object? contexts() => wrapped(
    'data',
    some(
      4,
      () => {
        'id': pick([model(), model(), model(), null]),
        'max_input_tokens': pick([null, 0, 8000, 64000, true]),
        'context_length': pick([null, 20000, 128000, 1.5]),
      },
    ),
  );

  String order() {
    final names = pick([
      ['model', 'tools', 'tetris', 'max_prompt'],
      ['tetris', 'model', 'max_prompt', 'tools', 'why'],
    ]);
    String cell(String name) => switch (name) {
      'model' => model(),
      'tools' => pick(['yes', 'yes', 'yes', 'yes', 'no', '']),
      'tetris' => pick(['1.0', '0.9', '0.85', ' 1 ', '0.84', '-', '1e0']),
      'max_prompt' => pick(['64000', '32000', '128000', '20000', '9000', '']),
      _ => 'żó',
    };
    return [
      names.join('\t'),
      for (var i = random.nextInt(8); i > 0; i--) names.map(cell).join('\t'),
      if (chance(3)) 'kilo/a',
      if (chance(20)) '',
    ].join(pick(['\n', '\n', '\r\n']));
  }

  String version() => pick([
    '3.8.52-web',
    '3.8.60-web',
    '3.10.1-web',
    '4.0.0-web',
    '4.0.0',
    'latest',
    '4.1.0-rc1-web',
  ]);

  String deadLogins(DateTime at) => pick([
    '',
    '[]',
    '{',
    jsonEncode({for (final name in some(3, () => pick(names))) name: 'then'}),
    jsonEncode({'gone': 3, pick(names): stamp(at)}),
  ]);

  String alert(DateTime at) => pick([
    '{x',
    '[1]',
    jsonEncode({
      if (chance(50)) 'last_restart': pick([stamp(at), 'x', null]),
      if (chance(50)) 'down_since': pick([stamp(at), '', null]),
      if (chance(50))
        'degraded_day': pick([
          at.toUtc().toIso8601String().substring(0, 10),
          '2020-01-01',
        ]),
    }),
  ]);

  ({int status, Object? body}) reply() => pick([
    answer('OK'),
    answer('OK'),
    answer('  żó \n'),
    answer(''),
    answer(null),
    (status: 401, body: 'żó'),
    (status: 503, body: ''),
    (status: 200, body: <String, Object?>{}),
    (status: 200, body: <Object?>[]),
    (status: 200, body: '{broken'),
  ]);

  /// Puts the next state of a gateway at [at] into both [worlds].
  void steer(List<World> worlds, DateTime at) {
    final connections = wrapped('connections', [
      for (var i = random.nextInt(6); i > 0; i--) connection(at, i),
    ]);
    final combos = this.combos();
    final contexts = this.contexts();
    final models = {
      for (final name in names)
        for (final end in ['a', 'b', 'c/d'])
          if (chance(70)) '$name/$end': reply(),
      if (chance(95)) comboName: chance(50) ? answer('OK') : reply(),
    };
    final tags = [
      for (final name in some(4, version)) {'name': name, 'size': 1},
      if (chance(5)) {'size': 1},
    ];
    final faults = {
      for (final path in [
        '/api/auth/login',
        '/api/providers',
        '/api/combos',
        '/v1/models',
        '/hub',
      ])
        if (chance(4)) path: pick([401, 404, 500]),
    };
    final signal = chance(85);
    final files = <String, String?>{
      'home/.config/omniroute/order.tsv': chance(95) ? order() : null,
      'home/.config/omniroute/api_key': chance(98) ? 'key\n' : null,
      'home/.config/omniroute/admin_password': chance(98) ? 'pass w\n' : null,
      if (chance(15)) 'dead': chance(80) ? '' : null,
      if (chance(10)) 'sick': chance(50) ? '' : null,
      if (chance(15)) 'status': pick([null, 'exited\n', 'running\n']),
      'bad_image': chance(30) ? 'diegosouzapw/omniroute:4.0.0-web' : null,
      for (final name in [
        ...['inspect', 'rm', 'stop', 'start', 'restart', 'cp', 'run', 'pull'],
        'notify',
      ])
        'fail_$name': chance(4) ? '' : null,
      if (chance(10)) 'signal.env': pick([null, 'API_BASE_URL=x\n']),
      for (final MapEntry(:key, :value) in {
        'dead_logins.json': () => deadLogins(at),
        'alert.json': () => alert(at),
        'image': () => pick([
          'diegosouzapw/omniroute:${version()}\n',
          ' \n',
          'other:5000/x',
        ]),
      }.entries)
        if (chance(20))
          'home/.local/state/omniroute-gateway/omni-test/$key': value(),
      if (chance(20))
        for (final day in some(5, () => random.nextInt(9)))
          'home/data/backups/omniroute/omni-test/2020010$day-1-a.tar.gz': 'old',
    };
    for (final world in worlds) {
      world
        ..requests.clear()
        ..connections = connections
        ..combos = combos
        ..contexts = contexts
        ..models = models
        ..tags = tags
        ..faults = faults
        ..signal = signal;
      for (final MapEntry(:key, :value) in files.entries) {
        if (value != null) {
          world.write(key, value);
        } else if (world.file(key) case final file when file.existsSync()) {
          file.deleteSync();
        }
      }
    }
  }
}

/// The Python twin, one call at a time.
class Python {
  Python._(this._process)
    : _answers = StreamIterator(
        _process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      );

  static Future<Python> start() async {
    final process = await Process.start(
      '/usr/bin/python3',
      ['test/twin_driver.py'],
      environment: {
        'PYTHONPATH': '../omniroute_offload:../kuhy_credit:../kuhy_credit/src',
        'PYTHONUTF8': '1',
        'PYTHONDONTWRITEBYTECODE': '1',
      },
    );
    process.stderr.transform(utf8.decoder).listen(stderr.write);
    return Python._(process);
  }

  final Process _process;
  final StreamIterator<String> _answers;

  /// The exit code, or `crash ...`, and both outputs.
  Future<Said> call(
    World world,
    String op, {
    List<String> args = const [],
    String stdin = '',
    DateTime? at,
    Map<String, Object?> more = const {},
  }) async {
    _process.stdin.writeln(
      jsonEncode({
        'op': op,
        'env': world.environment,
        'at': (at ?? DateTime.now()).microsecondsSinceEpoch / 1000000,
        'hub': '${world.url}/hub',
        'server': world.url,
        'scratch': world.scratch,
        'args': args,
        'stdin': stdin,
        ...more,
      }),
    );
    if (!await _answers.moveNext()) throw StateError('the Python twin died');
    final [code, out, err] = jsonDecode(_answers.current) as List<Object?>;
    return (code: code, out: '$out', err: '$err');
  }

  void stop() => _process.kill();
}

typedef Said = ({Object? code, String out, String err});

/// The two have other words for an error of the system and for a JSON object
/// in the log.
String plain(String text) => text
    .replaceAllMapped(
      RegExp(
        r"\[Errno 2\] No such file or directory: '([^']*)'"
        "|PathNotFoundException: Cannot open file, path = '([^']*)' "
        r'\(OS Error: No such file or directory, errno = 2\)',
      ),
      (found) => 'no file ${found[1] ?? found[2]}',
    )
    .replaceAll(
      RegExp(
        'Remote end closed connection without response'
        '|Connection closed before full header was received',
      ),
      'line broke',
    )
    .replaceAll(
      RegExp('(?<=signal notify failed: |hedging restored: ).*'),
      'why',
    );

/// What was asked of [world]. Python asks again for a list that it has.
List<String> asked(World world) {
  final requests = <String>[];
  for (final request in world.requests.map(plain)) {
    final again = request.startsWith('GET /api/combos ');
    if (!again || request != requests.lastOrNull) requests.add(request);
  }
  return requests;
}

/// What [world] holds after a command, its words made the same.
Map<String, Object?> leftIn(World world) => {
  for (final MapEntry(:key, :value) in world.left.entries)
    if (!key.endsWith('/alert.json'))
      key: plain(value).replaceAll(RegExp(r'"at": [\d.]+'), '"at": 0')
    // An update of Python writes this one again, with the same in it.
    else if (_objectIn(value) case final state when state.isNotEmpty)
      key: state,
};

Map<String, Object?> _objectIn(String text) {
  try {
    final data = jsonDecode(text);
    return data is Map<String, Object?> ? data : const {};
  } on FormatException {
    return const {};
  }
}

void main() {
  final seed = int.parse(Platform.environment['SEED'] ?? '1');
  final rounds = int.parse(Platform.environment['ROUNDS'] ?? '60');
  late Python python;
  late Directory temp;
  late World ours;
  late World theirs;

  setUpAll(() async {
    python = await Python.start();
    temp = Directory.systemTemp.createTempSync('omniroute_twin');
    ours = await World.start(Directory('${temp.path}/ours'));
    theirs = await World.start(Directory('${temp.path}/theirs'));
  });
  tearDownAll(() async {
    python.stop();
    await ours.stop();
    await theirs.stop();
    temp.deleteSync(recursive: true);
  });

  test('a text is cut at the same places', () async {
    final fuzz = Fuzz(seed);
    for (var i = 0; i < rounds * 10; i++) {
      final text = fuzz
          .some(30, () => fuzz.pick(['a', '\n', '😀', 'ż']))
          .join();
      final size = 1 + fuzz.random.nextInt(8);
      final said = await python.call(
        theirs,
        'chunks',
        more: {'text': text, 'size': size},
      );
      expect(
        partsOf(text, size: size),
        jsonDecode(said.out),
        reason: 'SEED=$seed ${jsonEncode(text)} by $size',
      );
    }
  });

  test('the gateway is kept the same', () async {
    final fuzz = Fuzz(seed);
    var steps = 0;
    var crashes = 0;
    for (var round = 0; round < rounds; round++) {
      ours.reset();
      theirs.reset();
      var at = DateTime.utc(2026, 12, 1, fuzz.random.nextInt(24), 30);
      for (var step = 0; step < 5; step++) {
        at = at.add(
          Duration(minutes: fuzz.random.nextInt(50), milliseconds: 1),
        );
        fuzz.steer([ours, theirs], at);
        final command = fuzz.pick([
          ...['health', 'health', 'health', 'update', 'update', 'combo'],
          ...['backup', 'start'],
        ]);
        final locks = [
          if (command == 'health' && fuzz.chance(5))
            for (final world in [ours, theirs])
              FileLock.tryOf(
                (world.file(
                  'home/.local/state/omniroute-gateway/omni-test/lock',
                )..parent.createSync(recursive: true)).path,
              )!,
        ];
        final log = StringBuffer();
        final out = StringBuffer();
        final (code, said) = await (
          runGateway(
            [command],
            gateway: ours.gateway(log, at: at),
            out: out,
          ),
          python.call(theirs, 'gateway', args: [command], at: at),
        ).wait;
        for (final lock in locks) {
          lock.release();
        }
        final reason =
            'SEED=$seed round $round step $step: $command\n'
            '--- python\n${said.out}${said.err}\n--- dart\n$out$log';
        steps++;
        if ('${said.code}'.startsWith('crash')) {
          // What Python cannot read, this skips; they are no longer alike.
          crashes++;
          break;
        }
        expect(
          [code, plain(ours.plain('$out')), plain(ours.plain('$log'))],
          [
            said.code,
            plain(theirs.plain(said.out)),
            plain(theirs.plain(said.err)),
          ],
          reason: reason,
        );
        expect(asked(ours), asked(theirs), reason: reason);
        expect(leftIn(ours), leftIn(theirs), reason: reason);
      }
    }
    expect(crashes, lessThan(steps / 10 + 2), reason: 'too few compared');
  });

  group('with files in all kinds of places', () {
    late List<String> places;

    setUpAll(() {
      for (final world in [ours, theirs]) {
        world.reset();
        for (final MapEntry(:key, :value) in {
          'public': 'git@github.com:a/public.git',
          'private': 'https://github.com/a/private',
          'lab': 'https://gitlab.com/a/public',
          'bare': null,
          'scratch/in': 'https://github.com/a/private/',
        }.entries) {
          final repo = world.file(key).path;
          for (final arguments in [
            ['init', '-q', repo],
            if (value != null) ['-C', repo, 'remote', 'add', 'origin', value],
          ]) {
            expect(Process.runSync('git', arguments).exitCode, 0);
          }
          world
            ..write('$key/sub/big.txt', 'zażółć\r\n' * 7000)
            ..write('$key/a.txt', 'a\r\nb\rc\n');
        }
        world
          ..write('scratch/big.log', 'line\n' * 13000)
          ..write('scratch/edge.log', 'x' * 60000)
          ..write('scratch/.env.local', 'x' * 70000)
          ..write('scratch/id_rsa', 'x')
          ..write('scratch/my_secret.txt', 'x')
          ..write('scratch/leak.txt', 'the key: ghp_${'a1' * 16}')
          ..write('home/.ssh/config', 'x')
          ..write('home/.sshd/config', 'x')
          ..write('home/notes.txt', 'x' * 70000)
          ..write('gh_a_public', 'PUBLIC')
          ..write('gh_a_private', 'PRIVATE')
          ..write('gh_kuhyx_utils', 'PUBLIC');
        Link(
          '${world.folder.path}/scratch/link',
        ).createSync('${world.folder.path}/private/a.txt');
        Link(
          '${world.folder.path}/public/out',
        ).createSync('${world.folder.path}/home');
      }
      places = [
        for (final repo in ['public', 'private', 'lab', 'bare', 'scratch/in'])
          for (final file in ['', '/a.txt', '/sub/big.txt', '/no/such.txt'])
            '$repo$file',
        for (final file in [
          ...['big.log', 'edge.log', '.env.local', 'id_rsa', 'my_secret.txt'],
          ...['leak.txt', 'link', 'nothing', '../home/notes.txt', ''],
          './/big.log',
        ])
          'scratch/$file',
        ...['home/.ssh/config', 'home/.sshd/config', 'home/notes.txt'],
        ...['home/.ssh', 'public/out/notes.txt', 'public/out/.ssh/config'],
      ];
    });

    /// Puts a random memory of what GitHub said into both.
    void remember(Fuzz fuzz) {
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final cache = fuzz.pick([
        null,
        '',
        '[]'.substring(1),
        jsonEncode({
          for (final slug in ['a/public', 'a/private', 'kuhyx/utils'])
            if (fuzz.chance(40))
              slug: {
                'visibility': fuzz.pick(['PUBLIC', 'PRIVATE']),
                'at': now - fuzz.pick([10, 86000, 90000]),
              },
        }),
      ]);
      final fails = fuzz.chance(10);
      for (final world in [ours, theirs]) {
        final file = world.file(
          'home/.cache/omniroute_offload/visibility.json',
        );
        if (file.existsSync()) file.deleteSync();
        if (cache != null) world.write(file.path.split('rs/').last, cache);
        final fail = world.file('fail_gh');
        if (fails) {
          fail.createSync();
        } else if (fail.existsSync()) {
          fail.deleteSync();
        }
      }
    }

    /// Runs [call] on both, [ask] with its own buffers.
    Future<void> compare(
      String why,
      Future<int> Function(World world, StringSink out, StringSink err) ask,
      Future<Said> Function(World world) call, {
      int crash = 0,
    }) async {
      ours.requests.clear();
      theirs.requests.clear();
      final out = StringBuffer();
      final err = StringBuffer();
      final (code, said) = await (ask(ours, out, err), call(theirs)).wait;
      final reason =
          'SEED=$seed $why\n--- python ${said.code}\n${said.out}${said.err}\n'
          '--- dart\n$out$err';
      if ('${said.code}'.startsWith('crash')) {
        expect(code, crash, reason: reason);
        return;
      }
      expect(code, said.code, reason: reason);
      expect(ours.plain('$out'), theirs.plain(said.out), reason: reason);
      if (said.err.startsWith('usage: ')) return;
      List<String> lines(World world, String text) =>
          [...const LineSplitter().convert(plain(world.plain(text)))]..sort();
      expect(lines(ours, '$err'), lines(theirs, said.err), reason: reason);
      // After a failure Python still asks about the other parts.
      if (code == 3) return;
      expect(
        [...ours.requests]..sort(),
        [...theirs.requests]..sort(),
        reason: reason,
      );
      expect(leftIn(ours), leftIn(theirs), reason: reason);
    }

    String at(World world, String place) => '${world.folder.path}/$place';

    test('the same files may go out', () async {
      final fuzz = Fuzz(seed);
      for (final place in [...places, null, null]) {
        remember(fuzz);
        List<String> args(World world) =>
            place == null ? const [] : [at(world, place)];
        await compare(
          '$place',
          (world, out, err) =>
              runCheckDir(args(world), privacy: world.privacy, err: err),
          (world) => python.call(world, 'dir', args: args(world)),
          crash: 2,
        );
      }
    });

    test('a read gets the same advice', () async {
      final fuzz = Fuzz(seed);
      for (var i = 0; i < rounds; i++) {
        remember(fuzz);
        final place = fuzz.pick(places);
        final extra = fuzz.chance(15)
            ? {
                fuzz.pick(['limit', 'offset']): 3,
              }
            : const <String, Object?>{};
        final tool = fuzz.chance(90) ? 'Read' : 'Edit';
        final odd = fuzz.chance(10)
            ? fuzz.pick([
                ...['', '{', '[]', '3', '{"tool_name": "Read"}'],
                '{"tool_name": "Read", "tool_input": {}}',
                '{"tool_name": "Read", "tool_input": {"file_path": 3}}',
              ])
            : null;
        String payload(World world) =>
            odd ??
            jsonEncode({
              'tool_name': tool,
              'tool_input': {'file_path': at(world, place), ...extra},
            });
        await compare(
          '$place $odd',
          (world, out, err) => runReadHook(
            Stream.value(utf8.encode(payload(world))),
            privacy: world.privacy,
            out: out,
          ),
          (world) => python.call(world, 'hook', stdin: payload(world)),
        );
      }
    });

    test('free-llm asks and answers the same', () async {
      final fuzz = Fuzz(seed);
      for (var i = 0; i < rounds; i++) {
        remember(fuzz);
        final reply = fuzz.pick([
          answer('yes', usage: {'prompt_tokens': 3, 'completion_tokens': 4}),
          answer(' żó\n', usage: {'prompt_tokens': 3}),
          answer(2.5, usage: <String, Object?>{}),
          answer('no usage'),
          fuzz.reply(),
          (status: 429, body: 'ż' * 300),
        ]);
        for (final world in [ours, theirs]) {
          world.models = {comboName: reply, 'kilo/a': answer('from kilo')};
          final dead = world.file('dead');
          if (i % 20 == 7) {
            dead.createSync();
          } else if (dead.existsSync()) {
            dead.deleteSync();
          }
        }
        final files = fuzz.some(2, () => fuzz.pick(places));
        final flag = fuzz.pick(['-f', '--file']);
        final more = [
          if (fuzz.chance(20)) '--force',
          if (fuzz.chance(20)) ...['-m', 'kilo/a'],
          if (fuzz.chance(20)) '--max-tokens=${fuzz.pick(['9', 'x', ''])}',
          if (fuzz.chance(90)) fuzz.pick(['what?', 'żó "a"', '', 'a\nb']),
          if (fuzz.chance(5)) 'two',
          if (fuzz.chance(3)) '--nope',
        ];
        List<String> args(World world) => [
          for (final file in files) ...[flag, at(world, file)],
          ...more,
        ];
        final stdin = fuzz.pick([
          ...['', '', 'some\r\nlines', 'sk-${'a-' * 12}', 'żółw 😀\n' * 20000],
        ]);
        await compare(
          '$files $more ${stdin.length}',
          (world, out, err) => runAsk(
            args(world),
            piped: Stream.value(utf8.encode(stdin)),
            environment: world.environment,
            privacy: world.privacy,
            server: world.url,
            out: out,
            err: err,
          ),
          (world) => python.call(world, 'ask', args: args(world), stdin: stdin),
          crash: 3,
        );
      }
    });
  });
}

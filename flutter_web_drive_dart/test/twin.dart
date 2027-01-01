/// Gives the same browser and the same words to both twins: same answers, same
/// commands to the browser, same programs, same files.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_web_drive/src/page_js.dart';
import 'package:test/test.dart';

import 'support.dart';

const List<String> _labels = [
  'Save', 'Delete', 'Chapter 5', 'Mark read', 'Żółw\n 😀 ', 'a\nb\nSave', //
  'SAVE all', '', '"quoted"', '-5', 'x y',
];
const List<num> _places = [0, 5, 12.5, 100, 733, 878, 1399, -20, 123456.75];
const List<String> _flags = ['current', 'checked', 'focused', 'disabled'];
const List<String> _words = [
  'Save', 'save', 'b', 'a | b | Save', 'Żółw', 'Żółw | 😀', 'chapter', //
  'none', '-5', '', '-x y', 'tak nie', '--', '-7.5', '12', '1e3', 'abc',
];

/// The stamp in the name of a picture and the folder of a twin.
String _same(String text, String root) => text
    .replaceAll(RegExp(r'\d{8}-\d{6}-\d{3}'), 'STAMP')
    .replaceAll(root, 'ROOT');

/// Into how many suites the cases go.
const int _parts = 5;

/// The tests of one [part]: `twin_<part>_test.dart` share the cases out, and
/// run side by side.
void twinTests(int part) {
  final seed = int.parse(Platform.environment['SEED'] ?? '1');
  final rounds = int.parse(Platform.environment['ROUNDS'] ?? '300') / _parts;
  final random = Random(seed * _parts + part);
  T pick<T>(List<T> from) => from[random.nextInt(from.length)];
  bool chance(int percent) => random.nextInt(100) < percent;

  late Directory temp;
  late Process python;
  late StreamIterator<String> answers;
  late FakeBrowser browser;

  setUpAll(() async {
    temp = Directory.systemTemp.createTempSync('fwd-twin-');
    await compileTo('${temp.path}/fwd');
    Directory('${temp.path}/bin').createSync();
    for (final program in ['systemctl', 'systemd-run']) {
      File('${temp.path}/bin/$program').writeAsStringSync(
        '#!/bin/sh\n'
        '{ printf "%s" "\${0##*/}"; printf " <%s>" "\$@"; echo; } >>"\$CALLS"\n'
        'case "\$*" in *is-active*) exit "\$ACTIVE";; esac\n'
        'case "\$0" in *systemd-run) exit "\$RUN";; esac\n',
      );
      await Process.run('chmod', ['+x', '${temp.path}/bin/$program']);
    }
    python = await Process.start(
      '/usr/bin/python3',
      ['test/twin_driver.py'],
      environment: {
        'PYTHONPATH': Directory.current.parent.path,
        'PATH': '${temp.path}/bin:/usr/bin',
      },
    );
    unawaited(stderr.addStream(python.stderr));
    answers = StreamIterator(
      python.stdout.transform(utf8.decoder).transform(const LineSplitter()),
    );
    browser = await FakeBrowser.start();
  });

  tearDownAll(() async {
    await python.stdin.close();
    await browser.stop();
    temp.deleteSync(recursive: true);
  });

  Future<Object?> ask(Json call) async {
    python.stdin.writeln(jsonEncode(call));
    expect(await answers.moveNext(), isTrue, reason: 'Python ended');
    return jsonDecode(answers.current);
  }

  test('the JavaScript is the same', () async {
    expect(
      await ask({
        'js': [
          'ENABLE_JS', 'FLUTTER_READY_JS', 'FOCUS_JS', 'VIEWPORT_JS', //
          'COLLECT_JS', 'IMAGE_STATS_FN',
        ],
      }),
      {
        'ENABLE_JS': enableJs,
        'FLUTTER_READY_JS': flutterReadyJs,
        'FOCUS_JS': focusJs,
        'VIEWPORT_JS': viewportJs,
        'COLLECT_JS': collectJs,
        'IMAGE_STATS_FN': imageStatsFn,
      },
    );
  });

  List<String> verb() {
    final word = pick(_words);
    List<String> maybe(int percent, List<String> then) =>
        chance(percent) ? then : const [];
    final row = maybe(25, ['--row', pick(_labels)]);
    final few = [pick(_words), pick(_words), pick(_words)];
    return switch (random.nextInt(13)) {
      0 || 1 => [
        'tree',
        ...maybe(40, [
          '--filter',
          pick(['SA', 'button', 'ó', 'tap', '']),
        ]),
        ...maybe(30, [
          pick(['--all', '--al']),
        ]),
        ...row,
      ],
      2 || 3 => [
        'tap',
        word,
        ...maybe(40, ['--contains']),
      ],
      4 => [
        'tap-xy',
        pick(['1', '2.5', '-3', 'x']),
        pick(['7', '1e2', '.5']),
      ],
      5 => [
        'text',
        ...maybe(70, [word]),
        ...maybe(20, ['--stdin']),
        ...maybe(20, [
          '--file',
          pick(['${temp.path}/secret', '/none', '/']),
        ]),
      ],
      6 => [
        'key',
        pick(['Enter', 'Space', 'PageUp', 'F13', "it's"]),
      ],
      7 => [
        'scroll', '0', pick(['-300', '120.25', '1234567']), //
        ...maybe(40, [
          '--at',
          '5',
          ...maybe(80, ['-6.5']),
        ]),
      ],
      8 => [
        'wait',
        word,
        pick(['--timeout=0', '--timeout=0', '--timeout=51']),
        ...maybe(30, ['--contains']),
        ...maybe(40, ['--gone']),
        ...maybe(30, [
          '--flag',
          pick([..._flags, '']),
        ]),
        ...row,
      ],
      9 => [
        'eval',
        pick(['1', 'list', 'boom', 'bare', 'nothing']),
      ],
      10 => [
        'console',
        ...maybe(40, [
          '--limit',
          pick(['1', '2', '0', 'x']),
        ]),
        ...maybe(40, ['--warnings']),
        ...maybe(30, [
          pick(['--fail-on-error', '--fail']),
        ]),
      ],
      11 => [
        'shot',
        ...maybe(50, ['OUT//a/./b.png']),
        ...maybe(40, [
          '--min-colours',
          pick(['5', '1000']),
        ]),
      ],
      _ => pick([
        few, ['tap'], ['tap', 'a', 'b'], ['zzz'], [], ['stop'], //
        ['tree', '--nope', 'x'], ['wait', '--t', '1'], ['stop', '--x=1'],
        ['start', '--u', 'x'], ['start', '--url', 'x'], ['scroll', '1'],
        ['tree', '--row'], ['tree', '--all=1'], ['tap', '--', '-h'],
      ]),
    };
  }

  void shuffle() {
    browser
      ..status = chance(3) ? 404 : 200
      ..version = chance(4)
          ? {'User-Agent': 'Mozilla/5.0 Chrome/155'}
          : {'User-Agent': 'HeadlessChrome/155'}
      ..hasPage = !chance(3)
      ..targets = [
        {'type': 'iframe', 'url': 'http://x'},
      ]
      ..lostAt = chance(5) ? 'Runtime.evaluate' : null
      ..refused = chance(5)
          ? {
              pick(['Input.insertText', 'Log.enable', 'Runtime.evaluate']):
                  'not allowed',
            }
          : {}
      ..stats = {
        'w': 1400,
        'h': 879,
        'colours': pick([3, 812]),
        'stddev': pick([0, 0.25, 0.75, 41.349, 2.05]),
      }
      ..nodes = [
        for (var i = 1 + random.nextInt(7); i > 0; i--)
          node(
            i,
            label: pick(_labels),
            tag: pick(['flt-semantics', 'h2']),
            role: pick(['', 'button', 'textbox']),
            value: pick(['', '', '***', 'żar']),
            at: [for (var j = 0; j < 4; j++) pick(_places)],
            tappable: chance(50),
            flags: [
              for (final flag in _flags)
                if (chance(20)) flag,
            ],
          ),
      ]
      ..values = {
        'list': {
          'result': {
            'value': [
              1,
              1.5,
              'ż\n',
              null,
              true,
              {'a': <int>[]},
            ],
          },
        },
        'boom': {
          'exceptionDetails': {
            'text': 'Uncaught',
            'exception': {'description': 'Error: no\n  at x'},
          },
        },
        'bare': {
          'exceptionDetails': {'text': 'Uncaught'},
        },
        'nothing': {
          'result': {'type': 'undefined'},
        },
        if (chance(15))
          focusJs: {
            'result': {'value': false},
          },
      }
      ..events = {
        'Runtime.enable': [
          for (var i = random.nextInt(4); i > 0; i--)
            pick<Json>([
              {
                'method': 'Runtime.consoleAPICalled',
                'params': {
                  'type': pick(['error', 'warning', 'log', 'assert']),
                  'args': [
                    {'value': 'żle'},
                    {
                      'value': pick<Object?>([1, 2.5, true, null]),
                    },
                    {'description': 'Object'},
                    <String, Object?>{},
                  ],
                },
              },
              {
                'method': 'Runtime.exceptionThrown',
                'params': {
                  'exceptionDetails': {
                    'text': 'Uncaught',
                    if (chance(50)) 'exception': {'description': 'E: a\nb'},
                  },
                },
              },
            ]),
        ],
        'Log.enable': [
          {
            'method': 'Log.entryAdded',
            'params': {
              'entry': {
                'level': pick(['error', 'warning', 'info']),
                'text': '404',
              },
            },
          },
        ],
      };
  }

  /// Runs [argv] in both twins and compares all that they did.
  Future<void> compare(
    List<String> argv, {
    String active = '3',
    String run = '0',
    bool saved = true,
  }) async {
    final seen = <List<Object?>>[];
    for (final twin in ['python', 'dart']) {
      final root = Directory('${temp.path}/$twin')..createSync();
      final calls = File('${root.path}/calls')..writeAsStringSync('');
      if (saved) {
        Directory('${root.path}/art/app').createSync(recursive: true);
        File('${root.path}/art/app/state.json').writeAsStringSync(
          jsonEncode({
            'unit': 'u',
            'cdp_port': browser.port,
            'url': 'x',
            'profile': 'p', //
          }),
        );
      }
      final words = [
        '--app', 'app', //
        for (final word in argv) word.replaceFirst('OUT', root.path),
      ];
      final env = {
        'FWD_ARTEFACTS': '${root.path}/art',
        'CALLS': calls.path,
        'ACTIVE': active,
        'RUN': run,
      };
      browser.asked.clear();
      final List<Object?> answer;
      if (twin == 'python') {
        answer =
            (await ask({'argv': words, 'stdin': 'zażółć\n\n', 'env': env}))!
                as List;
      } else {
        final process = await Process.start(
          '${temp.path}/fwd',
          words,
          environment: {...env, 'PATH': '${temp.path}/bin:/usr/bin'},
        );
        process.stdin.write('zażółć\n\n');
        unawaited(process.stdin.close().catchError((_) {}));
        final texts = await Future.wait([
          process.stdout.transform(utf8.decoder).join(),
          process.stderr.transform(utf8.decoder).join(),
        ]);
        answer = [await process.exitCode, ...texts];
      }
      var said = _same('${answer[2]}', root.path);
      // The help is the own text of each twin, and so is why a line is gone.
      if (said.startsWith('usage')) {
        said = said.substring(said.lastIndexOf('flutter_web_drive: '));
      }
      said = said.replaceAll(
        RegExp(r'connection lost \(.*\)'),
        'connection lost',
      );
      seen.add([
        answer[0],
        _same('${answer[1]}', root.path),
        said,
        jsonDecode(jsonEncode(browser.asked)),
        _same(calls.readAsStringSync(), root.path),
        {
          for (final file in root.listSync(recursive: true).whereType<File>())
            if (!file.path.endsWith('/calls'))
              _same(file.path, root.path): _same(
                file.readAsStringSync(),
                root.path,
              ),
        },
      ]);
      root.deleteSync(recursive: true);
    }
    if ('${seen[0][0]}'.startsWith('crash')) {
      // Where Python ends in a traceback, Dart says in one line what failed.
      expect(seen[1][0], isIn([1, 2, 3]), reason: 'seed $seed: $argv');
      expect(seen[1][1], '');
      expect(seen[1][2], startsWith('flutter_web_drive: '));
      for (final twin in seen) {
        twin.removeRange(0, 3);
      }
    }
    expect(seen[1], seen[0], reason: 'seed $seed: $argv');
  }

  test('each verb does the same on random pages', () async {
    File('${temp.path}/secret').writeAsStringSync('hunter2\r\nż\n');
    for (var round = 0; round < rounds; round++) {
      shuffle();
      await compare(verb(), saved: !chance(4));
    }
  }, timeout: const Timeout(Duration(minutes: 20)));

  test('start and stop do the same', () async {
    for (var round = 0; round < rounds ~/ 10; round++) {
      shuffle();
      browser.values['location.href'] = {
        'result': {
          'value': pick(['http://app/#/x', 'about:blank']),
        },
      };
      await compare(
        [
          'start', '--url', 'http://app/', '--profile', 'OUT//profile/', //
          '--cdp-port', '${browser.port}',
          if (chance(30)) ...['--unit', 'my-unit'],
          if (chance(40)) ...[
            '--size',
            pick(['800x600', '800', '800x']),
          ],
        ],
        active: pick(['0', '3']),
        saved: chance(50),
      );
      await compare(['stop'], saved: chance(50));
    }
    // Nobody listens on that port, and systemd refuses the unit.
    await compare([
      'start', '--url', 'u', '--profile', 'OUT/p', '--cdp-port', '1', //
    ], run: '5');
  }, timeout: const Timeout(Duration(minutes: 20)));
}

/// Runs the compiled hooks and their Python twin on the same random repos and
/// notes, each against its own copy of a server that writes down what it hears.
@TestOn('linux')
@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

/// `SEED=n` gives other random cases.
final Random _random = Random(int.parse(Platform.environment['SEED'] ?? '5'));

/// `TWIN_CASES=n` gives more of them.
final int _cases = int.parse(Platform.environment['TWIN_CASES'] ?? '40');

T _pick<T>(List<T> items) => items[_random.nextInt(items.length)];
bool _maybe(double chance) => _random.nextDouble() < chance;

typedef _Note = Map<String, String>;

/// How the server answers.
enum _Mood { json, stream, noSession, odd, refuses, broken, gone }

/// A todo server with [notes].
class _Server {
  _Server._(this._http, this.notes, this.mood) {
    _http.listen(_answer);
  }

  static Future<_Server> start(List<_Note> notes, _Mood mood) async =>
      _Server._(await HttpServer.bind('127.0.0.1', 0), [
        for (final note in notes) {...note},
      ], mood);

  final HttpServer _http;
  final List<_Note> notes;
  final _Mood mood;

  /// What it heard.
  final List<String> heard = [];

  /// Known also after the server stopped.
  late final String url = 'http://127.0.0.1:${_http.port}/mcp';
  Future<void> stop() => _http.close(force: true);

  Future<void> _answer(HttpRequest request) async {
    final body = await utf8.decodeStream(request);
    final message = body.isEmpty ? null : jsonDecode(body) as Map;
    final headers = request.headers;
    heard.add(
      '${request.method} ${headers['authorization']} '
      '${headers['mcp-session-id']} ${jsonEncode(message)}',
    );
    final reply = request.response;
    final code = switch (mood) {
      _Mood.refuses => 401,
      _Mood.broken => 503,
      _ => message?['id'] == null ? 202 : 200,
    };
    reply.statusCode = code;
    if (code == 200) {
      if (mood != _Mood.noSession) reply.headers.set('Mcp-Session-Id', 's-1');
      final result = message!['method'] == 'tools/call'
          ? _tool(message['params'] as Map)
          : {'serverInfo': <String, Object?>{}};
      final text = jsonEncode({
        'jsonrpc': '2.0',
        'id': message['id'],
        if (result case final result?)
          'result': result
        else
          'error': {'code': -32602, 'message': 'no such tool'},
      });
      if (mood == _Mood.odd && message['method'] == 'tools/call') {
        reply.write("not 'JSON' \n ż ${'x' * 90}");
      } else if (mood == _Mood.stream) {
        reply.headers.set('Content-Type', 'text/event-stream');
        reply.add(utf8.encode(': hi\nevent: message\ndata: $text\n\n'));
      } else {
        reply.headers.set('Content-Type', 'application/json');
        reply.add(utf8.encode(text));
      }
    }
    await reply.close();
  }

  Map<String, Object?>? _tool(Map<dynamic, dynamic> params) {
    final given = params['arguments'] as Map;
    Map<String, Object?> say(String text, {bool wrong = false}) => {
      'content': [
        {'type': 'text', 'text': text},
        {'type': 'image'},
      ],
      if (wrong) 'isError': true,
    };
    String row(_Note n) => [
      n['id']!.substring(0, 8), n['status'], n['priority'], n['repo'] ?? '-', //
      n['title'],
    ].join('\t');
    _Note? find(String id) =>
        notes.where((n) => n['id']!.startsWith(id)).firstOrNull;
    switch (params['name']) {
      case 'list_tasks':
        return say(
          notes
              .where((n) => n['status'] == given['status'])
              .where((n) => given['repo'] == null || n['repo'] == given['repo'])
              .map(row)
              .join('\n'),
        );
      case 'search_tasks':
        return say(
          notes
              .where((n) => n['body']!.contains(given['query'] as String))
              .map(row)
              .join('\n'),
        );
      case 'get_task':
        final note = find(given['id'] as String);
        if (note == null) return say('no task ${given['id']}', wrong: true);
        return say(
          [
            for (final key in ['id', 'priority', 'status', 'repo'])
              if (note[key] case final value?) '$key: $value',
            if (note['done_check'] case final check?) 'done_check: $check',
            '---',
            '# ${note['title']}',
            note['body'],
          ].join('\n'),
        );
      case 'close_task':
        final note = find(given['id'] as String)!;
        if (note['title']!.contains('stuck')) {
          return say('it is locked', wrong: true);
        }
        note['status'] = 'done';
        return say('ok');
      case 'add_task':
        notes.add({
          for (final MapEntry(:key, :value) in given.entries) '$key': '$value',
          'id': '${'${notes.length}'.padLeft(8, 'e')}-new',
          'status': 'open',
        });
        return say('ok');
    }
    return null;
  }
}

const List<String> _checks = [
  'true', 'false', 'exit 3', r'kill -9 $$', 'test -e file.txt', //
  'git rev-parse HEAD', r'test -z "$GIT_DIR"', 'true\necho two lines; true',
  '  true  ', 'no-such-program', 'cat; echo x; echo y >&2; touch ran.txt',
];
const List<String> _titles = [
  'Fix it', 'stuck note', '# A title', 'zażółć 😀', 'with\ttab', 'a | b', //
];
const List<String> _origins = [
  'git@github.com:kuhyx/NAME.git', 'https://github.com/kuhyx/NAME', //
  'https://github.com/kuhyx/NAME.git/', 'ssh://git@github.com:22/kuhyx/NAME',
  'https://x.y/kuhyx/NAME?a=b#c', '/srv/git/NAME.git', '', 'NAME',
  'host:NAME.git',
];

String _id() =>
    [
      for (final width in [8, 4, 4, 12])
        for (var i = 0; i < width; i++) '0123456789abcdef'[_random.nextInt(16)],
    ].join().replaceFirstMapped(
      RegExp('^(.{8})(.{4})(.{4})'),
      (m) => '${m[1]}-${m[2]}-${m[3]}-',
    );

List<_Note> _notes(int count) => [
  for (var i = 0; i < count; i++)
    {
      'id': _id(),
      'status': _maybe(0.85) ? 'open' : 'done',
      'priority': _pick(['low', 'high']),
      if (_maybe(0.95)) 'repo': 'kuhyx/${_pick(['one', 'one', 'two', 'far'])}',
      if (_maybe(0.85)) 'done_check': _pick(_checks),
      'title': _pick(_titles),
      'body': _maybe(0.15)
          ? 'text\n check: Manual \nmore'
          : _pick(['', 'PR kuhyx/one#7', 'PR kuhyx/one#8\n---\nid: x']),
    },
];

const List<String> _bodies = [
  '## Todo:\n- Fix it\n- new | done_check: true\n\n* third |done_check:\nend',
  '### TODO\r\n- a | b | Done_Check:  x | y \r\n-   \r\n- zażółć 😀',
  'Text\n- not this\n',
  '# todo: \n1. no',
  '',
];

/// The answer of `gh`; with [well] a list of merged pull requests.
String _pulls({required bool well}) => _pick([
  for (final merged in [null, '2026-01-01', '2026-01-01'])
    jsonEncode([
      for (final number in [7, 8, if (_maybe(0.5)) 9])
        {
          'number': number,
          'body': _maybe(0.1) ? null : _pick(_bodies),
          'merged_at': merged,
        },
    ]),
  if (!well) ...['[]', '{"message": "no"}', '[{"body": "x"}]', 'nonsense'],
]);

const String _gh = r'''
#!/bin/bash
echo "$*" | sed 's/[0-9a-f]\{40\}/SHA/' >>"$HOME/gh.log"
case "$(cat "$HOME/gh.mode")" in
missing) echo "gh: Not Found (HTTP 404)" >&2; exit 1 ;;
offline) echo "  no network  " >&2; exit 1 ;;
quiet) exit 4 ;;
esac
cat "$HOME/gh.json"
''';

void _run(String folder, String program, List<String> args) {
  final done = Process.runSync(
    program,
    args,
    workingDirectory: folder,
    environment: {
      for (final who in ['AUTHOR', 'COMMITTER']) ...{
        'GIT_${who}_DATE': '2026-01-01T00:00:00Z',
        'GIT_${who}_NAME': 'x',
        'GIT_${who}_EMAIL': 'x@y',
      },
      'GIT_CONFIG_GLOBAL': '/dev/null',
    },
  );
  if (done.exitCode != 0) throw StateError('$program $args: ${done.stderr}');
}

/// Fills [home] with repos, `gh`, a token and trusted checks; with [well]
/// GitHub is there and knows the repos.
void _fill(String home, List<_Note> notes, {required bool well}) {
  void put(String name, String text) => File('$home/$name')
    ..createSync(recursive: true)
    ..writeAsStringSync(text);
  for (final name in ['one', 'two', 'plain/deep']) {
    Directory('$home/src/$name').createSync(recursive: true);
  }
  for (final name in ['one', 'two']) {
    final repo = '$home/src/$name';
    final origin = (well ? _origins.first : _pick(_origins)).replaceAll(
      'NAME',
      name,
    );
    _run(repo, 'git', ['init', '-q', '-b', 'main']);
    if (origin.isNotEmpty) {
      _run(repo, 'git', ['remote', 'add', 'origin', origin]);
    }
    if (_maybe(0.5)) put('src/$name/file.txt', 'x');
    _run(repo, 'git', ['add', '-A']);
    for (var i = 0; i < 3; i++) {
      final trailers = [
        for (final note in notes)
          if (_maybe(0.6))
            [
              'Todo: ${_maybe(0.5) ? note['id'] : note['id']!.substring(0, 8)}',
              _pick(['', ' and why']),
            ].join(),
        'Todo: ${_pick(['12345678', 'nonsense', 'deadbee'])}',
      ];
      final message = 'c$i\n\n${trailers.join('\n')}';
      _run(repo, 'git', ['commit', '-q', '--allow-empty', '-m', message]);
    }
    if (_maybe(0.8)) {
      _run(repo, 'git', [
        'update-ref',
        'ORIG_HEAD',
        'HEAD~${1 + _random.nextInt(2)}',
      ]);
    }
  }
  put('bin/gh', _gh);
  _run(home, 'chmod', ['755', 'bin/gh']);
  put('gh.json', _pulls(well: well));
  final mode = _pick(['', '', '', '', 'missing', 'offline', 'quiet']);
  put('gh.mode', well ? '' : mode);
  if (_maybe(0.95)) put('.config/todo-mcp-client/token', ' secret\n');
  if (_maybe(0.8)) {
    final lines = [
      '# checks that may run',
      for (final check in _checks)
        if (_maybe(0.8)) '${sha256.convert(utf8.encode(check.trim()))}  # x',
    ];
    put('.config/todo-hooks/trusted-checks', lines.join('\n'));
  }
  if (_maybe(0.5)) {
    put('.claude/scripts/capped.sh', '#!/bin/bash\nexec "\$@"\n');
    _run(home, 'chmod', ['755', '.claude/scripts/capped.sh']);
  }
}

/// Every file of [home] that is not git's: name, mode and text.
String _tree(String home) => Process.runSync('bash', [
  '-c',
  _look,
], workingDirectory: home).stdout.toString();

const String _look = r'''
find . -name .git -prune -o -printf '%P %y %m\n' | sort
find . -name .git -prune -o -type f -print | sort | xargs -d '\n' tail -n +1
''';

List<String> _command(List<_Note> notes) => _pick([
  ['closer'],
  ['closer'],
  ['sweep'],
  [
    'sweep',
    _pick(['--dry-run', '--dry', '--report=r.txt', '--tr=none', '--d']),
  ],
  [
    'sweep',
    '--report',
    _pick(['a/b.txt', '-x', '-1', '--dry-run']),
  ],
  [
    'sweep',
    _pick(['--re', 'x', '--dry-run=1', '--what', '--']),
  ],
  ['trust', '--seed-open'],
  ['trust', _pick(notes)['id']!.substring(0, 8)],
  ['trust', _pick(notes)['id']!],
  [
    'trust',
    if (_maybe(0.5)) ...['ffffffff', 'x'] else 'ffffffff',
  ],
  ['import-pr'],
  ['import-pr', 'post-merge', 'x'],
  [
    'import-pr',
    'post-rewrite',
    _pick(['rebase', 'rebase', 'amend']),
  ],
  ['import-pr', 'post-rewrite'],
  [
    'import-pr',
    '--range',
    _pick(['HEAD~2..HEAD', 'no..HEAD']),
  ],
  [
    'import-pr',
    _pick(['--range', 'x']),
  ],
  ['session-start'],
  ['session-start'],
  _pick([
    [],
    ['what'],
  ]),
]);

void main() {
  final top = Directory.systemTemp.createTempSync('todo_hooks');
  final exe = '${top.path}/todo_hooks';
  final utils = Directory('..').absolute.path;
  setUpAll(() {
    _run('.', 'dart', ['compile', 'exe', 'bin/todo_hooks.dart', '-o', exe]);
  });
  tearDownAll(() => top.deleteSync(recursive: true));

  /// What the hooks say, do, ask the server for and leave behind.
  Future<Map<String, Object>> watch(
    List<String> program,
    List<String> args,
    String home,
    String folder,
    String stdin,
    List<_Note> notes,
    _Mood mood,
  ) async {
    final server = await _Server.start(notes, mood);
    final url = server.url;
    if (mood == _Mood.gone) await server.stop();
    final process = await Process.start(
      program.first,
      [...program.skip(1), ...args],
      workingDirectory: '$home/$folder',
      environment: {
        'HOME': home,
        'PATH': '$home/bin:${Platform.environment['PATH']}',
        'PYTHONPATH': utils,
        'PYTHONDONTWRITEBYTECODE': '1',
        'TODO_MCP_URL': url,
        'PRE_COMMIT_REWRITE_COMMAND': 'rebase',
        'GIT_CONFIG_GLOBAL': '/dev/null',
        'GIT_CEILING_DIRECTORIES': home,
      },
    );
    // A program that reads nothing may be gone before the text is written.
    unawaited(process.stdin.done.then((_) {}, onError: (_) {}));
    process.stdin.write(stdin);
    try {
      await process.stdin.close();
    } on SocketException {
      // Gone already.
    }
    final said = process.stdout.transform(utf8.decoder).join();
    final err = process.stderr.transform(utf8.decoder).join();
    final code = await process.exitCode;
    String same(String text) =>
        text.replaceAll(url, 'URL').replaceAll(home, 'HOME');
    final result = {
      'code': code,
      'out': same(await said),
      'heard': server.heard,
      'tree': same(_tree(home)),
      'err': (await err).contains('Traceback') ? await err : '',
    };
    if (mood != _Mood.gone) await server.stop();
    return result;
  }

  test('the same words, requests and files as Python', () async {
    for (var i = 0; i < _cases; i++) {
      final notes = _notes(1 + _random.nextInt(14));
      final mood = _maybe(0.6) ? _Mood.json : _pick(_Mood.values);
      final args = _command(notes);
      final folder = _pick(['src/one', 'src/one', 'src/two', 'src/plain/deep']);
      final (home, twin) = ('${top.path}/a', '${top.path}/b');
      Directory(home).createSync();
      _fill(home, notes, well: _maybe(0.6));
      _run(top.path, 'cp', ['-a', home, twin]);
      final elsewhere = _pick(['', '{', '[]', '{"cwd": "HOME/src/two"}']);
      final head = Process.runSync('git', [
        'rev-parse', 'HEAD~2', //
      ], workingDirectory: '$home/src/one').stdout.toString().trim();
      final stdin = args.firstOrNull == 'session-start'
          ? elsewhere
          : 'old $head\nold\n';
      final [dart, python] = [
        for (final (program, home) in [
          ([exe], home),
          (['python3', '-m', 'todo_hooks'], twin),
        ])
          await watch(
            program,
            args,
            home,
            folder,
            stdin.replaceAll('HOME', home),
            notes,
            mood,
          ),
      ];
      for (final key in dart.keys) {
        final reason = 'case $i, $key: $args in $folder, $mood';
        expect(dart[key], python[key], reason: reason);
      }
      for (final folder in [home, twin]) {
        Directory(folder).deleteSync(recursive: true);
      }
    }
  });
}

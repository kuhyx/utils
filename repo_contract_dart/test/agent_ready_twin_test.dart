/// Runs the compiled AgentReady gate and its Python twin on the same sites,
/// with a checker that prints what it was given.
@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'twin.dart';

const String _driver = '''
import os, sys
from pathlib import Path
from repo_contract import agent_ready_gate as gate
gate.CHECKER = Path(os.environ["REPO_CONTRACT_UTILS"]) / "agent_ready/check.sh"
sys.exit(gate.main(sys.argv[1:]))
''';

/// Prints its words and the whole copy: names, kinds, modes, times, links.
const String _checker = r'''
echo "$1 $(basename "$2") $3"
if [[ "$1" == dist ]]; then
    cd "$2/.." || exit 9
    find . \( -name node_modules -prune -o -not -type d \) \
        -printf '%P %y %m %l %s ' -a \( -path './out/*' -o -path ./node_modules -o -printf '%T@' \) \
        -printf '\n' | LC_ALL=C sort
    find . -type d -not -path './node_modules*' -printf '%P\n' | LC_ALL=C sort
fi
exit "${FAKE_RC:-0}"
''';

const String _oddFiles = r'''
printf x > "$1"/$'\xff'
touch -d 2020-02-03T04:05:06.789 "$1/run.sh"
mkdir "$1/empty"
''';
const String _build = 'mkdir -p out && echo x > out/i.html';
const String _site = '[agent_ready]\ndist = "out"\n';

void main() {
  late final Directory top;
  late final String gate;
  late final Map<String, String> environment;

  setUpAll(() {
    top = Directory.systemTemp.createTempSync('repo_contract_gate');
    put(top.path, 'utils/agent_ready/check.sh', _checker);
    Directory('${top.path}/tmp').createSync();
    gate = '${top.path}/gate';
    final compiled = Process.runSync('dart', [
      'compile', 'exe', 'bin/check_agent_ready.dart', '-o', gate, //
    ]);
    expect(compiled.exitCode, 0, reason: '${compiled.stderr}');
    environment = {
      'REPO_CONTRACT_UTILS': '${top.path}/utils',
      'PYTHONPATH': Directory('..').absolute.path,
      'PYTHONDONTWRITEBYTECODE': '1',
      'TMPDIR': '${top.path}/tmp',
    };
  });
  tearDownAll(() => top.deleteSync(recursive: true));

  void same(
    String repo,
    List<String> args, {
    int rc = 0,
    int? code,
    String? says,
  }) {
    final words = ['--repo', repo, ...args];
    final rows = [
      for (final (program, first) in [
        (gate, <String>[]),
        ('python3', ['-c', _driver]),
      ])
        Process.runSync(
          program,
          [...first, ...words],
          environment: {...environment, 'FAKE_RC': '$rc'},
          stdoutEncoding: latin1,
          stderrEncoding: latin1,
        ),
    ];
    final [mine, theirs] = rows;
    final reason = '$repo $args\n${mine.stderr}\n${theirs.stderr}';
    expect(mine.exitCode, theirs.exitCode, reason: reason);
    expect(mine.stdout, theirs.stdout, reason: reason);
    expect(mine.stderr, theirs.stderr, reason: reason);
    if (code != null) expect(mine.exitCode, code, reason: reason);
    if (says != null) expect('${mine.stdout}${mine.stderr}', contains(says));
    expect(Directory('${top.path}/tmp').listSync(), isEmpty);
  }

  String site(String name, Map<String, String> files, {bool git = true}) {
    final repo = '${top.path}/$name';
    Directory(repo).createSync();
    files.forEach((key, value) => put(repo, key, value));
    if (git) Process.runSync('git', ['init', '-q', repo]);
    return repo;
  }

  test('sites of every kind', () {
    same(site('none', {}), [], code: 0, says: 'no website');
    same(
      site('typo', {'repo-contract.toml': '[agent_ready]\nx = 1\n'}),
      [],
      code: 2,
    );
    same(
      site('skip', {'repo-contract.toml': '[agent_ready]\nskip = "a"\n'}),
      [],
      code: 0,
      says: 'skipped: a',
    );
    same(
      site('undeclared', {
        'package.json': '{"scripts": {"build": "x"}}',
        'index.html': '',
      }),
      [],
      code: 1,
      says: 'web build detected',
    );
    final url = site('url', {
      'repo-contract.toml': '[agent_ready]\nurl = "https://x.y"\nact = true\n',
    });
    for (final (rc, code) in [(0, 0), (1, 1), (3, 0)]) {
      same(url, [], rc: rc, code: code);
    }
    same(url, ['--strict'], rc: 3, code: 3);
    same(
      site('built', {'repo-contract.toml': _site, 'out/a': ''}),
      [],
      code: 0,
    );
  });

  test('a build runs in a copy, and the repo stays as it is', () {
    final files = {
      'repo-contract.toml':
          '${_site}build = "$_build"\ninstall = "echo in >> node_modules/installed"\n',
      '.gitignore': 'out/\nsecret\nnode_modules\n',
      'secret': 'x', 'out/live': 'x', 'a b/ż "x"\n.txt': 'x', //
      'run.sh': '\x01x', 'gone': 'x', 'node_modules/p/x': '',
      'sub/node_modules/q': '', 'sub/.git/HEAD': '', '-n': 'x',
    };
    for (final git in [true, false]) {
      final repo = site('copy$git', files, git: git);
      Link('$repo/link').createSync('run.sh');
      Link('$repo/lost').createSync('nowhere');
      Link('$repo/folder').createSync('a b');
      Process.runSync('bash', ['-c', _oddFiles, 'x', repo]);
      if (git) {
        Process.runSync('git', ['-C', repo, 'add', '-A']);
        File('$repo/gone').deleteSync();
        // Python stops at a name that is not UTF-8.
        final odd = Process.runSync(
          'bash',
          [
            '-c', r'"$1" --repo "$2"', 'x', gate, repo, //
          ],
          environment: environment,
          stdoutEncoding: latin1,
        );
        expect(odd.exitCode, 0, reason: '${odd.stderr}');
        expect(odd.stdout, contains('\xff f 644'));
        expect(odd.stdout, isNot(contains('secret')));
        Process.runSync('bash', [
          '-c', r'''rm "$1"/$'\xff'; git -C "$1" add -A''', 'x', repo, //
        ]);
      }
      same(repo, [], code: 0, says: 'dist out');
      expect(File('$repo/node_modules/installed').existsSync(), isFalse);
      same(repo, ['--install'], code: 0);
      expect(
        File('$repo/node_modules/installed').readAsStringSync(),
        'in\nin\n',
      );
      expect(Directory('$repo/out').listSync().single.path, endsWith('live'));
    }
  });

  test('a build that fails shows its end', () {
    for (final (i, build) in [
      'seq 60; echo no >&2; exit 4',
      'exit 1',
      r'[ $pnpm_config_verify_deps_before_run = false ] && kill -9 $$',
    ].indexed) {
      final repo = site('fail$i', {
        'repo-contract.toml': "${_site}build = '$build'\n",
        if (i == 1) 'package.json': '{}',
      });
      same(repo, [], code: 1, says: i == 1 ? 'pnpm install' : 'exit ');
    }
  });

  test('a stopped gate leaves no copy', () async {
    final mark = File('${top.path}/started');
    final repo = site('slow', {
      'repo-contract.toml': "${_site}build = 'touch $mark; sleep 20'\n"
          .replaceFirst('$mark', mark.path),
    });
    for (final (signal, code) in [
      (ProcessSignal.sigterm, 143),
      (ProcessSignal.sigint, 130),
    ]) {
      final run = await Process.start(gate, [
        '--repo', repo, //
      ], environment: environment);
      while (!mark.existsSync()) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      mark.deleteSync();
      expect(Directory('${top.path}/tmp').listSync(), hasLength(1));
      run.kill(signal);
      expect(await run.exitCode, code);
      expect(Directory('${top.path}/tmp').listSync(), isEmpty);
    }
  });
}

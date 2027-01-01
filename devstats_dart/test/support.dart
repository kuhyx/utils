import 'dart:io';
import 'dart:math';

/// The address that always counts.
const String kuhy = 'krzysztofrudnicki0@gmail.com';

/// A time far from midnight.
const int noon = 1795003200;

/// Made-up repos in a folder of their own, by the git of this PC without the
/// settings of its user.
class Repos {
  /// Creates the folder.
  Repos(this._random) : folder = Directory.systemTemp.createTempSync('devst') {
    Directory(src).createSync();
  }

  final Random _random;
  final Directory folder;

  String get src => '${folder.path}/src';

  static const List<String> _names = [
    ...['lib/main.dart', 'lib/data/a.dart', 'data/words.txt', 'README.md'],
    ...['docs/a/b.py', 'pubspec.lock', 'package.json', 'web/app.min.js'],
    ...['addons/gut/x.gd', 'addons/godot_dev_tools/y.gd', 'l10n/app_pl.arb'],
    ...['zażółć gęślą.py', 'a b\tc.sh', 'new\nline.go', 'tsconfig.app.json'],
    ...['requirements-dev.txt', 'x.g.dart', 'scene.tscn', 'LICENSE', 'none'],
  ];
  static const List<String> _emails = [
    ...[kuhy, kuhy, 'KrzysztofRudnicki0@Gmail.com', 'agent@x.pl', 'Ż@x.pl'],
  ];
  static const List<String> _subjects = [
    ...['fix', 'add: a thing', 'odd \x1f sign', 'zażółć', 'fix'],
  ];

  T _one<T>(List<T> from) => from[_random.nextInt(from.length)];
  bool may(double chance) => _random.nextDouble() < chance;

  String git(String at, List<String> words, {int? time, String? email}) {
    final done = Process.runSync(
      'git',
      words,
      workingDirectory: at,
      environment: {
        'GIT_CONFIG_GLOBAL': '/dev/null',
        'GIT_CONFIG_NOSYSTEM': '1',
        for (final who in ['AUTHOR', 'COMMITTER']) ...{
          'GIT_${who}_NAME': 'A',
          'GIT_${who}_EMAIL': email ?? kuhy,
          'GIT_${who}_DATE': '@${time ?? noon} +0000',
        },
      },
    );
    if (done.exitCode != 0) throw StateError('git $words: ${done.stderr}');
    return '${done.stdout}'.trim();
  }

  int get _time => noon - (pow(_random.nextDouble(), 2) * 330 * 86400).toInt();

  void _commit(String at) {
    final file = File('$at/${_one(_names)}');
    if (file.existsSync() && may(0.3)) {
      final to = '$at/moved/${_random.nextInt(99)}.py';
      Directory('$at/moved').createSync();
      file.renameSync(to);
    } else if (may(0.1)) {
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync([0, _random.nextInt(256), 2]);
    } else {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(
        [
          for (
            var i = _random.nextInt(3000);
            i > 0;
            i -= 1 + _random.nextInt(9)
          )
            '$i\n',
        ].join(),
      );
    }
    git(at, ['add', '-A']);
    git(
      at,
      ['commit', '-q', '--allow-empty', '-m', _one(_subjects)],
      time: _time,
      email: _one(_emails),
    );
  }

  /// A repo with a few commits, tags and a branch of origin.
  void make(String name) {
    final at = '$src/$name';
    Directory(at).createSync();
    git(at, [
      'init',
      '-q',
      '-b',
      _one(['main', 'main', 'master', 'trunk']),
    ]);
    if (may(0.1)) return;
    for (var i = 1 + _random.nextInt(6); i > 0; i--) {
      _commit(at);
      if (may(0.2)) git(at, ['tag', 'light$i']);
      if (may(0.2)) git(at, ['tag', '-a', '-m', 'x', 'full$i'], time: _time);
    }
    if (may(0.3)) _pushed(at);
    if (may(0.2)) git(at, ['worktree', 'add', '-q', '-d', '$src/$name-wt']);
    if (may(0.2)) git(src, ['clone', '-q', at, 'a-$name-copy']);
    if (may(0.2)) _rewritten(at, '$name-archive');
    if (may(0.1)) {
      Directory('$src/$name-broken/.git').createSync(recursive: true);
    }
  }

  /// A commit that only origin has, as after a push from a worktree.
  void _pushed(String at) {
    final branch = git(at, ['branch', '--show-current']);
    final before = git(at, ['rev-parse', 'HEAD']);
    _commit(at);
    final origin = 'refs/remotes/origin/$branch';
    git(at, ['update-ref', origin, 'HEAD']);
    if (may(0.5)) git(at, ['symbolic-ref', 'refs/remotes/origin/HEAD', origin]);
    git(at, ['reset', '-q', '--hard', before]);
  }

  /// The same work in new commits, with one file less.
  void _rewritten(String at, String name) {
    git(src, ['clone', '-q', at, name]);
    git('$src/$name', [
      ...['filter-branch', '-f', '--index-filter'],
      'git rm -q --cached --ignore-unmatch lib/main.dart',
    ]);
  }

  void remove() => folder.deleteSync(recursive: true);
}

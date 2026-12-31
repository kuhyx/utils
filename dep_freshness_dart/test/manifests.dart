// Templates of whole lines read worse when they are cut.
// ignore_for_file: lines_longer_than_80_chars
// ignore_for_file: missing_whitespace_between_adjacent_strings

import 'dart:math';

/// Random manifests, most of them right and some with a broken line.
class Manifests {
  /// Creates the source; the same [random] gives the same files.
  Manifests(this.random);

  /// Decides everything.
  final Random random;

  /// One of [all].
  T pick<T>(List<T> all) => all[random.nextInt(all.length)];

  /// True once in [n] times.
  bool now(int n) => random.nextInt(n) == 0;

  static const _names = [
    'http', 'path', 'left-pad', 'lints', 'flutter_lints', 'crdt-sync', //
    'ruff', 'A.b_c', 'serde', 'flutter', 'yaml', 'zod', 'x1',
  ];
  static const _urls = [
    'https://github.com/kuhyx/utils', 'https://github.com/kuhyx/utils.git', //
    'git@github.com:kuhyx/utils.git', 'https://example.org/a/b',
  ];

  String get _name => pick(_names);
  String get _version =>
      '${random.nextInt(3)}.${random.nextInt(3)}'
      '${now(5) ? '' : '.${random.nextInt(4)}'}'
      '${now(8) ? pick(['-beta.1', 'rc1', '+2', '-dev', '.post1']) : ''}';
  String get _spec => switch (random.nextInt(9)) {
    0 => '^$_version',
    1 => '~$_version',
    2 => '>=$_version <$_version',
    3 => '==$_version',
    4 => pick(['any', '*', '', 'latest', 'v$_version', '=$_version', '1']),
    _ => _version,
  };
  String get _tag => '${now(4) ? '' : '$_name-'}v$_version';

  String _many(int most, String Function() one) =>
      [for (var i = random.nextInt(most + 1); i > 0; i--) one()].join();

  /// A value that a YAML or TOML reader does not see as text.
  String get _odd => pick(['1.0', '1', 'true', '[]', '{}', '1979-05-27', '""']);

  /// A key given twice is no YAML for Dart, and pub refuses it as well.
  String _once(int most, String Function() one) => {
    for (var i = random.nextInt(most + 1); i > 0; i--)
      if (one() case final row) row.trim().split(':').first: row,
  }.values.join();

  String _pubspec() {
    String one() => switch (random.nextInt(9)) {
      0 => '  $_name:\n    path: ../x\n',
      1 =>
        '  $_name:\n    git:\n      url: ${pick(_urls)}\n'
            '      ref: ${now(9) ? _odd : _tag}\n      path: a\n',
      2 => '  $_name:\n    sdk: flutter\n',
      3 => '  $_name: ${now(2) ? 'null' : _odd}\n',
      4 => "  $_name: '$_spec' # why\n",
      _ => '  $_name: ${_spec.startsWith('>') ? 'any' : _version}\n',
    };
    return 'name: a\n${now(3) ? '' : 'environment:\n  sdk: ^$_version\n'}'
        '${now(9) ? 'dependencies:\n' : 'dependencies:\n${_once(4, one)}'}'
        '# more\ndev_dependencies:\n${_once(3, one)}'
        '${now(2) ? '' : 'dependency_overrides:\n${_once(2, one)}'}';
  }

  String _lock() =>
      'packages:\n${_once(6, () => '  $_name:\n    dependency: "direct"\n'
          '    version: "$_version"\n')}sdks:\n  dart: ">=3.0.0"\n';

  String _npm() {
    String one() =>
        '    "${now(4) ? '@a/' : ''}$_name": '
        '${now(12) ? pick(['1', 'null', '{"a": "1.0.0"}']) : '"${pick([_spec, _spec, _spec, 'workspace:*', 'file:../x', 'npm:zod@1.0.0'])}"'}';
    String section(String key, int most) {
      final rows = [for (var i = random.nextInt(most + 1); i > 0; i--) one()];
      return '  "$key": {\n${rows.join(',\n')}\n  }';
    }

    return '{\n${[
      '  "name": "a"',
      if (now(2)) '  "engines": {"node": "$_spec"}',
      if (now(2)) '  "packageManager": "${pick(['pnpm@', 'pnpm', '@a/b@'])}$_version"',
      section('dependencies', 4),
      section('devDependencies', 3),
      if (now(3)) section('peerDependencies', 2),
      if (now(3)) section(pick(['resolutions', 'overrides']), 2),
    ].join(',\n')}\n}\n';
  }

  String get _requirement => switch (random.nextInt(8)) {
    0 => '$_name @ git+${pick(_urls)}@$_tag#subdirectory=a',
    1 => '$_name @ https://example.org/a.whl',
    2 => '$_name[extra]>=$_version; python_version < "3.9"',
    3 => pick(['-r x.txt', '# text', '', './here', 'git+https://a/b', '!']),
    4 => _name,
    _ => '$_name==$_version${now(4) ? '  # why' : ''}',
  };

  String _pyproject() {
    String list(int most) =>
        '[\n${_many(most, () => "  '$_requirement',\n")}]\n';
    return '[project]\nname = "a"\n'
        '${now(3) ? '' : 'requires-python = ">=$_version"\n'}'
        '${now(12) ? 'dependencies = $_odd' : 'dependencies = ${list(4)}'}\n'
        '[project.optional-dependencies]\ndev = ${list(2)}'
        '[dependency-groups]\ntest = ${list(2)}'
        '${now(4) ? 'all = [{include-group = "test"}, "$_requirement"]\n' : ''}';
  }

  String _cargo() {
    String one() =>
        '$_name${random.nextInt(9)} = ${switch (random.nextInt(6)) {
          0 => '{ path = "../x" }',
          1 => '{ version = "$_spec", features = ["a"] }',
          2 => now(2) ? _odd : '{ git = "https://a/b" }',
          _ => '"$_spec"',
        }}\n';
    return '[package]\nname = "a"\n[dependencies]\n${_many(4, one)}'
        '[dev-dependencies]\n${_many(3, one)}';
  }

  String _goMod() {
    String one() =>
        '\tgithub.com/a/$_name v$_version'
        '${now(3) ? ' // indirect' : ''}\n';
    return 'module a\n\ngo 1.${random.nextInt(30)}\n\n'
        'require (\n${_many(4, one)})\nrequire ${one().trim()}\n'
        '${now(3) ? 'replace a => ../a\n' : ''}';
  }

  String _workflow() =>
      'jobs:\n  a:\n    steps:\n${_many(4, () => '      - uses: x@v1\n'
          '        with: ${now(2) ? '' : '\n          '}'
          '${now(4) ? '{' : ''}${pick(['flutter', 'node', 'python', 'java'])}-version: '
          '${pick([_version, '"$_version"', "'3.x'", '[1, 2]', '', 'stable', r'${{ matrix.v }}', 'lts'])}'
          '${now(4) ? ' }' : ''}${now(5) ? ' # why' : ''}\n')}';

  String _catalog() {
    String version() => switch (random.nextInt(4)) {
      0 => 'version.ref = "${pick(['a', 'b', 'c'])}"',
      1 =>
        'version = { ${pick(['strictly', 'require', 'prefer'])} = "$_version" }',
      _ => 'version = "${now(5) ? '0123abc' : _version}"',
    };
    String library() =>
        '$_name${random.nextInt(9)} = ${switch (random.nextInt(4)) {
          0 => '"com.github.a:$_name:$_version"',
          1 => '{ group = "a.b", name = "$_name", ${version()} }',
          2 => '{ module = "a.b:$_name" }',
          _ => '{ module = "com.github.a:$_name", ${version()} }',
        }}\n';
    return '[versions]\na = "$_version"\nb = { strictly = "$_version" }\n'
        '[libraries]\n${_many(4, library)}[plugins]\n'
        '${_many(2, () => 'p${random.nextInt(9)} = ${now(2) ? '"a.b:$_version"' : '{ id = "a.b", ${version()} }'}\n')}';
  }

  /// The files of one repo: paths from its root, and texts.
  Map<String, String> repo() {
    final all = <String, String Function()>{
      'pubspec.yaml': _pubspec,
      'pubspec.lock': _lock,
      'package.json': _npm,
      'pyproject.toml': _pyproject,
      'requirements${now(2) ? '-dev' : ''}.txt': () =>
          _many(6, () => '$_requirement\n'),
      'Cargo.toml': _cargo,
      'go.mod': _goMod,
      '.fvmrc': () => pick([
        '{"flutter": "$_version"}', '{"flutter": "stable"}', //
        '{"flutter": 3}', '[]', '{}', 'x',
      ]),
      '.nvmrc': () => pick(['v$_version\n', '22\n', 'lts/*', '', ' \n1.0.0\n']),
      '.python-version': () => '$_version\n${now(3) ? '3.9.1\n' : ''}',
      '.github/workflows/ci.yml': _workflow,
      'gradle/libs.versions.toml': _catalog,
      'gradle/wrapper/gradle-wrapper.properties': () =>
          'a=b\ndistributionUrl=https\\://services.gradle.org/distributions/'
          'gradle-$_version-${pick(['bin', 'all', 'src'])}.zip\n',
      'dep.lock': () =>
          '# a package\nname = $_name\nversion=$_version-1\n'
          'repo = https://a.org/x.db\n${now(2) ? 'sha256=ABC\n' : ''}',
    };
    return {
      for (final MapEntry(:key, value: write) in all.entries)
        if (now(3))
          '${pick(['', '', 'app/', 'ż ó/'])}$key': _scar(
            write(),
            strict: key.startsWith('py') || key.startsWith('pub'),
          ),
    };
  }

  /// Breaks [text] in one place, once in six times.
  ///
  /// Two kinds are [strict]: the YAML readers part on a key given twice and on
  /// odd line ends, and Python reads a text among the groups letter by letter.
  String _scar(String text, {bool strict = false}) {
    if (!now(6) || text.isEmpty) return text;
    final lines = text.split('\n');
    final at = random.nextInt(lines.length);
    switch (random.nextInt(5)) {
      case 0:
        // Without its first line a map can end up in the one above.
        strict ? lines.removeLast() : lines.removeAt(at);
      case 1:
        if (!strict) lines.insert(at, lines[random.nextInt(lines.length)]);
      case 2:
        lines[at] += pick([
          ' ',
          '"',
          if (!strict) ...['\r', '\u2028', '\t#', ',', 'ż'],
        ]);
      case 3:
        return lines.join('\r\n');
      case _:
        return text.substring(0, random.nextInt(text.length));
    }
    return lines.join('\n');
  }
}

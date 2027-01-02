import 'dart:io';

import 'package:utils_scripts/src/shell.dart';
import 'package:utils_scripts/src/versions.dart';

/// The start of a tag, and the folder whose code the tag holds.
const Map<String, String> _tags = {
  'sickdays': 'sickdays',
  'sync_settings_ui': 'sync_settings_ui',
  'game-recording': 'game_recording',
  'godot-dev-tools': 'godot_dev_tools',
  'app-errors': 'app_errors',
  'kuhy-credit': 'kuhy_credit',
  'platform_location': 'platform_location',
  'calendar_handoff': 'calendar_handoff',
  'trip_map': 'trip_map',
  'rtdb-relay': 'rtdb_relay',
  'relay_http_flutter': 'relay_http_flutter',
  'fuzzy_search': 'fuzzy_search',
  'ts_core': 'ts_core',
  'phone_claude': 'phone_claude',
  'holds_dart': 'holds_dart',
  'python_compat_dart': 'python_compat_dart',
  'earned_time_dart': 'earned_time_dart',
  'kuhy_credit_dart': 'kuhy_credit_dart',
  'freedays_dart': 'freedays_dart',
  'sickdays_dart': 'sickdays_dart',
  'sickdays_picker': 'sickdays_picker',
  'rtdb_relay_dart': 'rtdb_relay_dart',
  'gatelock_dart': 'gatelock_dart',
  'gatelock_window': 'gatelock_window',
  'tray_icon_dart': 'tray_icon_dart',
};

/// Files no app gets from a pin: docs, lock files, tests and generators. A
/// release for these alone would make every app with a pin update for nothing.
const List<String> _notShipped = [
  ':(exclude,glob)**/*.md',
  ':(exclude,glob)**/uv.lock',
  ':(exclude,glob)**/pubspec.lock',
  ':(exclude,glob)**/pnpm-lock.yaml',
  ':(exclude,glob)**/tests/**',
  ':(exclude,glob)**/test/**',
  ':(exclude,glob)**/example/**',
  ':(exclude,glob)**/dart_test.yaml',
  ':(exclude,glob)kuhy_credit/generator/**',
  ':(exclude,glob)kuhy_credit_dart/tool/**',
  ':(exclude,glob)**/*.test.ts',
];

final RegExp _version = RegExp(
  r'^(?:version(?: =|:)|  "version":) *"?([^",]+)"?,?$',
);

/// Installs the parts of utils that run on this machine and proves that they
/// are live; `--verify-only` installs nothing.
///
/// Healthy means: the tag of every released library is on origin and holds the
/// code of HEAD, and the sickdays command and the ingest of app-errors run the
/// code of this checkout.
Future<int> runDeploy(List<String> args) async {
  for (final arg in args) {
    if (arg == '-h' || arg == '--help') {
      stdout
        ..writeln('Usage: deploy.sh [--verify-only]')
        ..writeln(
          '  --verify-only  run the health checks without installing anything',
        );
      return 0;
    }
    if (arg != '--verify-only') fail('Unknown option: $arg');
  }
  final utils = utilsHome;
  if (args.isEmpty) {
    for (final (what, folder) in [
      ('sickdays', 'sickdays'),
      ('the app-errors ingest', 'app_errors'),
    ]) {
      _log('installing $what from $utils/$folder');
      final code = await run(['$utils/$folder/install.sh']);
      if (code != 0) return code;
    }
  }
  final healthy = [
    for (final MapEntry(key: prefix, value: folder) in _tags.entries)
      _checkTag(utils, prefix, folder),
    ..._checkSickdays(utils),
    _checkAppErrors(utils),
  ].every((ok) => ok);
  _log(healthy ? 'healthy' : 'health check FAILED');
  return healthy ? 0 : 1;
}

void _log(String what) => stderr.writeln('deploy: $what');

bool _ok(String what) {
  _log('ok: $what');
  return true;
}

bool _bad(String what) {
  _log('FAIL -- $what');
  return false;
}

/// The version that a pyproject.toml, pubspec.yaml or package.json names.
String? _versionOf(String manifest) {
  final file = File(manifest);
  if (!file.existsSync()) return null;
  return file
      .readAsLinesSync()
      .map((line) => _version.firstMatch(line)?.group(1))
      .nonNulls
      .firstOrNull;
}

/// The newest version of a library and its Flutter and web parts: a release of
/// one part raises only the version of that part.
String _newestVersion(String library) {
  final own = [
    for (final name in [
      'pyproject.toml',
      'pubspec.yaml',
      'addons/dev_tools/dev_tools.cfg',
      'package.json',
    ])
      if (File('$library/$name').existsSync()) '$library/$name',
  ];
  final versions = [
    for (final manifest in [
      ...own.take(1),
      '$library/flutter/pubspec.yaml',
      '$library/web/package.json',
    ])
      ?_versionOf(manifest),
  ]..sort(compareVersions);
  return versions.lastOrNull ?? '';
}

/// Code past its tag never reaches the apps that pin it.
bool _checkTag(String utils, String prefix, String folder) {
  final tag = '$prefix-v${_newestVersion('$utils/$folder')}';
  final ref = 'refs/tags/$tag';
  if (ask('git', [
        '-C', utils, 'fetch', '-q', 'origin', '+$ref:$ref', //
      ]).code !=
      0) {
    return _bad(
      '$tag is not on origin: tag and push it so the app pins resolve',
    );
  }
  final changed = must('git', [
    '-C', utils, 'diff', '--name-only', '--no-renames', tag, 'HEAD', //
    '--', folder, ..._notShipped,
  ]);
  if (changed.isEmpty) {
    return _ok('$tag is on origin and holds the code of HEAD');
  }
  return _bad(
    '$folder changed after $tag: bump its version and release it '
    '(${changed.replaceAll('\n', ', ')})',
  );
}

/// The bare `sickdays`, which the launcher runs, must be that of the venv, and
/// the venv must import the sickdays without text from this checkout.
List<bool> _checkSickdays(String utils) {
  final link = '$home/.local/bin/sickdays';
  final venv = '$home/.local/share/sickdays/venv/bin';
  String target(String path) => ask('readlink', ['-f', path]).out;
  final runs = target(link);
  final module = _moduleOf('$venv/python', 'sickdays');
  return [
    runs == target('$venv/sickdays') ||
        _bad("$link runs ${_orNothing(runs)}, not the venv's sickdays"),
    if (!module.startsWith('$utils/sickdays/'))
      _bad(
        'the sickdays venv imports ${_orNothing(module)}, '
        'not $utils/sickdays',
      )
    else if (File('${File(module).parent.path}/gui/_text.py').existsSync())
      _bad('the live sickdays still has gui/_text.py (the pre-text-free GUI)')
    else
      _ok('sickdays runs $module'),
  ];
}

bool _checkAppErrors(String utils) {
  const timer = 'app-errors-ingest.timer';
  if (ask('systemctl', ['--user', 'is-active', '--quiet', timer]).code != 0) {
    return _bad('$timer is not active');
  }
  final module = _moduleOf(
    '$home/.local/share/app-errors/venv/bin/python',
    'app_errors',
  );
  return module.startsWith('$utils/app_errors/')
      ? _ok('app-errors ingest runs $module')
      : _bad(
          'the app-errors venv imports ${_orNothing(module)}, '
          'not $utils/app_errors',
        );
}

/// Where the Python of a venv finds [package].
String _moduleOf(String python, String package) =>
    ask(python, ['-I', '-c', 'import $package; print($package.__file__)']).out;

String _orNothing(String text) => text.isEmpty ? 'nothing' : text;

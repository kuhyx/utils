import 'dart:convert';
import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/android_manifest.dart';
import 'package:repo_contract/src/files.dart';
import 'package:repo_contract/src/launcher_label.dart';
import 'package:repo_contract/src/png_ink.dart';
import 'package:repo_contract/src/repo_config.dart';
import 'package:repo_contract/src/stacks.dart';

const String _icon = 'assets/icon/icon_foreground.png';
// The message says where all the rules are, so no prompt has to.
const String _missing =
    '$_icon missing: every app needs a family icon, see'
    ' ~/src/testsAndMisc/python_pkg/app_icons/README.md'
    ' (or [launcher_icon] skip = "<why>" in $configName)';

/// The folders that make a Flutter package an app with an icon.
const List<String> platforms = [
  'android', 'ios', 'web', 'linux', 'windows', 'macos', //
];
const String _s = '[$pythonSpaceClass]';
final RegExp _sdk = RegExp('^$_s+sdk:$_s*flutter$_s*\$');
final RegExp _tail = RegExp('$_s+\$');
final RegExp _indented = RegExp('^$_s');

/// The tracked files of [repo] that fit [patterns]; null when git cannot say.
List<PythonPath>? trackedFiles(PythonPath repo, List<String> patterns) {
  final git = Process.runSync('git', [
    '-C', repo.text, 'ls-files', '-z', '--', ...patterns, //
  ], stdoutEncoding: const Utf8Codec(allowMalformed: true));
  if (git.exitCode != 0) return null;
  return [
    for (final name in (git.stdout as String).split('\x00'))
      if (name.isNotEmpty) PythonPath(name),
  ];
}

/// The lines, without comments, under [key] of the top level.
List<String> _block(PythonPath pubspec, String key) {
  final found = <String>[];
  var inside = false;
  for (final line in pythonSplitLines(readText(pubspec))) {
    final code = line.split('#').first.replaceFirst(_tail, '');
    if (code.isEmpty) continue;
    if (!_indented.hasMatch(code)) {
      inside = code == '$key:';
    } else if (inside) {
      found.add(code);
    }
  }
  return found;
}

/// A plugin has an `android/` but no launcher, so no rule here fits it.
bool _isPlugin(PythonPath pubspec) =>
    _block(pubspec, 'flutter').any((code) => pythonStrip(code) == 'plugin:');

bool _needsFlutter(PythonPath pubspec) =>
    _block(pubspec, 'dependencies').any(_sdk.hasMatch);

/// The folders of Flutter apps in [repo] that have any of [having]; only the
/// root is looked at outside git.
List<PythonPath> flutterApps(
  PythonPath repo, {
  List<String> having = const ['android'],
}) {
  final found =
      trackedFiles(repo, ['pubspec.yaml', '*/pubspec.yaml']) ??
      [PythonPath('pubspec.yaml')];
  return [
    for (final rel in found..sort((a, b) => a.compareTo(b)))
      if (!rel.parts.any(pruned.contains))
        if (repo / rel.parent.text case final app
            when having.any((name) => isFolder(app / name)) &&
                _needsFlutter(app / 'pubspec.yaml') &&
                !_isPlugin(app / 'pubspec.yaml'))
          app,
  ];
}

/// The `Name=` values of `[Desktop Entry]`, not of its actions.
List<String> _desktopNames(String text) {
  final names = <String>[];
  var inside = false;
  for (final line in pythonSplitLines(text)) {
    if (line.startsWith('[')) {
      inside = pythonStrip(line) == '[Desktop Entry]';
    } else if (inside && line.startsWith('Name=')) {
      names.add(pythonStrip(line.substring('Name='.length)));
    }
  }
  return names;
}

/// Rule 2: the name in every tracked `.desktop` file.
List<String> _desktopProblems(PythonPath repo) {
  final out = <String>[];
  for (final rel in trackedFiles(repo, ['*.desktop']) ?? <PythonPath>[]) {
    final text = pythonReadText((repo / rel.text).text);
    if (text == null) {
      out.add('${rel.text}: unreadable');
      continue;
    }
    final names = _desktopNames(text);
    if (names.isEmpty) out.add('${rel.text}: no Name= in [Desktop Entry]');
    for (final name in names) {
      out.addAll([
        for (final problem in labelProblems(name, words: true))
          '${rel.text}: Name=$problem',
      ]);
    }
  }
  return out;
}

/// Rule 4: the icon is there and fills the circle.
List<String> _iconRule(PythonPath app) {
  try {
    if (tableSkip(app, 'launcher_icon') != null) return [];
  } on ConfigError catch (error) {
    return ['$configName: ${error.message}'];
  }
  final path = app / _icon;
  return isFile(path) ? iconProblems(path, _icon) : [_missing];
}

/// The launcher rules (kuhy, 2026-10-23) that the Flutter apps of [repo] break,
/// apps in subfolders included:
///
/// 1. the name in the launcher, for an Android app;
/// 2. the name in each tracked `.desktop` file;
/// 3. a variant with its own suffix stays off the launcher;
/// 4. every app has the family icon (kuhy, 2026-12-18: "ALL apps have icons"),
///    unless its `repo-contract.toml` has `[launcher_icon] skip = "<why>"`.
///
/// A repo that nobody works on opts out with `[launcher] skip = "<why>"`.
List<String> launcherProblems(PythonPath repo) {
  final apps = flutterApps(repo, having: platforms);
  if (apps.isEmpty) return [];
  try {
    if (tableSkip(repo, 'launcher') != null) return [];
  } on ConfigError catch (error) {
    return ['launcher: $configName: ${error.message}'];
  }
  final out = <String>[];
  for (final app in apps) {
    final rel = app.relativeTo(repo)!.text;
    final prefix = rel == '.' ? 'launcher: ' : 'launcher [$rel]: ';
    out.addAll(
      [
        if (isFolder(app / 'android')) ...[
          ...appLabelProblems(app),
          ...variantProblems(app),
        ],
        ..._iconRule(app),
      ].map((problem) => '$prefix$problem'),
    );
  }
  return [...out, ..._desktopProblems(repo).map((p) => 'launcher: $p')];
}

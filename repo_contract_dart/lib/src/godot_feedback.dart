import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/files.dart';
import 'package:repo_contract/src/git.dart';
import 'package:repo_contract/src/repo_config.dart';

const String _since = '2027-01-02';
const String _loads = 'addons/dev_tools/dev_tools.gd';
const String _project = 'project.godot';
final RegExp _notTheGame = RegExp(r'^(?:tests?|fixtures|vendor|build|addons)$');

/// The day of the oldest first commit of [repo]; null before any commit.
String? _firstCommit(PythonPath repo) {
  try {
    final days = gitOutput(repo, [
      'log', '--max-parents=0', '--format=%as', 'HEAD', //
    ]).split('\n').where((day) => day.isNotEmpty).toList()..sort();
    return days.firstOrNull;
  } on ProcessException {
    return null;
  }
}

/// The Godot projects of [repo] without the shared F12 feedback addon (kuhy,
/// 2027-01-02: "use it in ALL future godot projects").
///
/// The package is the repo `godot-feedback`. Repos older than the rule may go
/// without; a repo with a reason has `[godot_feedback] skip = "<reason>"`.
List<String> godotFeedbackProblems(PythonPath repo) {
  final names = gitOutput(repo, [
    'ls-files', '-z', //
  ]).split('\x00').where((name) => name.isNotEmpty).toList();
  final games = [
    for (final name in names)
      if (PythonPath(name).name == _project &&
          !PythonPath(name).parent.parts.any(_notTheGame.hasMatch))
        name,
  ];
  if (games.isEmpty || tableSkip(repo, 'godot_feedback') != null) return [];
  final first = _firstCommit(repo);
  if (mainCheckoutName(repo) == 'godot-feedback' ||
      (first != null && first.compareTo(_since) < 0)) {
    return [];
  }
  return [
    for (final game in games)
      if (!names.any(
        (name) =>
            name.startsWith(game.substring(0, game.length - _project.length)) &&
            name.endsWith('.gd') &&
            readText(repo / name).contains(_loads),
      ))
        '$game: no F12 feedback; run ~/src/godot-feedback/mount.sh on its '
            'folder and load $_loads (godot-feedback/README.md)',
  ];
}

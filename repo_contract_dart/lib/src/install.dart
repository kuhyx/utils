import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/bootstrap.dart';
import 'package:repo_contract/src/check.dart';
import 'package:repo_contract/src/cli.dart';
import 'package:repo_contract/src/files.dart';
import 'package:repo_contract/src/precommit.dart';
import 'package:repo_contract/src/repo_config.dart';
import 'package:repo_contract/src/web.dart';

const String _hookId = 'repo-contract';
const String _shim = 'scripts/check_repo_contract.sh';
const String _gmsId = 'no-gms-signin';
const String _gmsShim = 'scripts/check_no_gms_signin.sh';

/// One part of a gate: its name in the report, whether the repo lacks it (or
/// has an old one), and what puts it there.
typedef _Piece = ({String name, bool lacks, void Function() put});

/// utils itself: its scripts are the real gates, never a shim.
bool _isUtils(PythonPath repo) => isFile(repo / 'repo_contract/check.py');

_Piece _shimPiece(PythonPath repo, String path) {
  final target = repo / path;
  final stem = path.substring('scripts/'.length, path.length - 3);
  final body = needText(template('$stem.shim.sh'));
  return (
    name: path,
    lacks: !isFile(target) || needText(target) != body,
    put: () => writeText(target, body, runs: true),
  );
}

_Piece _hookPiece(PythonPath repo, String id, String snippet) => (
  name: '$precommitName ($id hook)',
  lacks: needsHook(repo, id),
  put: () => writeHook(repo, needText(template(snippet))),
);

/// A pubspec.yaml beside an android folder, at the root or one level down.
bool isFlutterAndroid(PythonPath repo) =>
    !_isUtils(repo) &&
    [repo, ...globSorted(repo, RegExp('', dotAll: true))].any(
      (folder) =>
          isFile(folder / 'pubspec.yaml') && isFolder(folder / 'android'),
    );

/// The gate against a sign-in through Google's own services: each Flutter
/// Android app gets it, so that a new one cannot bring google_sign_in back.
List<_Piece> _gmsPieces(PythonPath repo) => [
  if (isFlutterAndroid(repo)) ...[
    _shimPiece(repo, _gmsShim),
    _hookPiece(repo, _gmsId, 'no-gms-signin-hook.yaml'),
  ],
];

/// The `files:` line of the AgentReady hook, as a YAML string in quotes.
String _filesLine(AgentReady settings) =>
    "        files: '${settings.hookFiles.replaceAll("'", "''")}'";

void _writeConfig(PythonPath repo, AgentReady settings) {
  final target = repo / configName;
  var body =
      '# Repo-contract settings, read by ~/src/utils/repo_contract.\n'
      '# [agent_ready]: this repo is a website and must pass the AgentReady\n'
      '# checker (~/src/utils/agent_ready). See repo_contract/web.py for '
      'keys.\n\n';
  if (isFile(target)) {
    body = needText(target);
    body = '$body${body.endsWith('\n') ? '' : '\n'}\n';
  }
  writeText(target, body + settings.render());
}

/// The AgentReady gate of a website: the table in repo-contract.toml (never
/// overwritten), the shim and the hook.
List<_Piece> _webPieces(PythonPath repo) {
  AgentReady? settings;
  var declared = true;
  try {
    settings = loadAgentReady(repo);
  } on ConfigError {
    return []; // The check reports it: never guess over a typo.
  }
  if (settings == null) {
    declared = false;
    settings = detectAgentReady(repo);
  }
  if (settings == null || settings.mode == 'skip') return [];
  final site = settings;
  final line = _filesLine(site);
  final hook = _hookPiece(repo, agentReadyHook, 'agent-ready-hook.yaml');
  return [
    (
      name: '$configName ([$agentReadyTable])',
      lacks: !declared,
      put: () => _writeConfig(repo, site),
    ),
    _shimPiece(repo, agentReadyShim),
    (
      name: hook.name,
      lacks: hook.lacks || hookLine(repo, agentReadyHook, 'files') != line,
      put: () {
        if (hook.lacks) hook.put();
        setHookLine(repo, agentReadyHook, 'files', line);
      },
    ),
  ];
}

List<_Piece> _ownPieces(PythonPath repo) => [
  if (!_isUtils(repo)) _shimPiece(repo, _shim),
  _hookPiece(repo, _hookId, 'pre-commit-snippet.yaml'),
];

/// Writes what [repo] lacks of the gates ([dry]: writes nothing) and gives the
/// names. A website also gets the AgentReady gate, a Flutter Android app the
/// one against the Google sign-in.
///
/// Each group is read after the one before it is written: they share a file.
Iterable<String> installGates(PythonPath repo, {bool dry = false}) sync* {
  for (final group in [_ownPieces, _webPieces, _gmsPieces]) {
    for (final piece in group(repo).where((piece) => piece.lacks).toList()) {
      if (!dry) piece.put();
      yield piece.name;
    }
  }
}

const Command _command = Command(
  'install_repo_contract_gate',
  'Puts the repo-contract gate into a repo, with its Commands section.',
  flags: {
    '--check': 'report, change nothing',
    '--no-bootstrap': 'gate pieces only',
  },
  rest: 'repo',
  least: 1,
  most: 1,
);

/// The installer: 0 the contract holds, 1 something is left to do by hand, 2
/// not a git repo.
int runInstall(List<String> args, {StringSink? out, StringSink? err}) {
  final (say, warn) = (out ?? stdout, err ?? stderr);
  final (given, code) = _command.read(args, say, warn);
  if (given == null) return code;
  final repo = fullPath(given.rest.single);
  if (!pathExists(repo / '.git')) {
    warn.writeln('install: $repo is not a git repo');
    return 2;
  }
  final dry = given.on.contains('--check');
  final List<String> found;
  try {
    for (final piece in installGates(repo, dry: dry)) {
      say.writeln('${dry ? 'would write' : 'wrote'}: $piece');
    }
    if (!dry && !given.on.contains('--no-bootstrap')) {
      for (final action in Bootstrap(repo).apply()) {
        say.writeln('bootstrap: $action');
      }
    }
    (found, _) = violations(repo);
  } on Unreadable catch (error) {
    warn.writeln('install: unreadable: $error');
    return 1;
  } on FileSystemException catch (error) {
    warn.writeln('install: $error');
    return 1;
  } on HookError catch (error) {
    warn.writeln('install: $error');
    return 1;
  } on ConfigError catch (error) {
    warn.writeln('install: $configName: ${error.message}');
    return 1;
  }
  for (final problem in found) {
    warn.writeln('repo-contract: ${repo.name}: $problem');
  }
  return found.isEmpty ? 0 : 1;
}

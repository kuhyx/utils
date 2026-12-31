import 'dart:io';

import 'package:dep_freshness/src/net.dart';
import 'package:dep_freshness/src/registries.dart';
import 'package:python_compat/python_compat.dart';

const String _usage =
    'usage: install_dependency_freshness [-h] [--check] [--fvm] repo';
const String _delegate = 'scripts/check_dependency_freshness.sh';
const String _config = '.pre-commit-config.yaml';
const String _hookId = 'id: dependency-freshness';
const String _hook = '$_config (dependency-freshness hook)';
const String _localRepo = '  - repo: local';
const String _emptyConfig = 'repos:\n$_localRepo\n    hooks:\n';

/// Installs the gate into a repo: the delegate script and the hook entry, both
/// from [templates]. A second run changes nothing.
///
/// [flutter] gives the newest stable Flutter for `--fvm`.
Future<int> runInstaller(
  List<String> args, {
  required String templates,
  StringSink? out,
  StringSink? err,
  Future<String?> Function() flutter = _newestFlutter,
}) async {
  final (say, warn) = (out ?? stdout, err ?? stderr);
  final flags = args.where((arg) => arg.startsWith('-')).toSet();
  final repos = args.where((arg) => !arg.startsWith('-')).toList();
  if (flags.contains('-h') || flags.contains('--help')) {
    say.writeln(
      '$_usage\n\nInstall the dependency-freshness gate into a repo.\n\n'
      '  --check   report what would be written, change nothing\n'
      '  --fvm     also pin the Flutter SDK in <repo>/.fvmrc',
    );
    return 0;
  }
  if (repos.length != 1 || !const {'--check', '--fvm'}.containsAll(flags)) {
    warn.writeln(_usage);
    return 2;
  }
  final repo = Directory(repos.single).absolute.path;
  final script = _read('$templates/delegate.sh');
  final drifted = _needsDelegate(repo, script);
  final hookless = !(_readIf('$repo/$_config') ?? '').contains(_hookId);

  if (flags.contains('--check')) {
    if (drifted) say.writeln('would write: $_delegate');
    if (hookless) say.writeln('would write: $_hook');
    if (!drifted && !hookless) say.writeln('gate already current');
    return 0;
  }
  if (drifted) {
    final target = File('$repo/$_delegate');
    target.parent.createSync(recursive: true);
    target.writeAsStringSync(script);
    final run = Process.runSync('chmod', ['755', target.path]);
    if (run.exitCode != 0) {
      warn.writeln('could not make $_delegate executable: ${run.stderr}');
      return 1;
    }
    say.writeln('wrote: $_delegate');
  }
  if (hookless) {
    final body = _withHook(
      _readIf('$repo/$_config') ?? _emptyConfig,
      _read('$templates/precommit-hook.yaml'),
    );
    if (body == null) {
      warn.writeln(
        '$repo/$_config has no `$_localRepo` block to add the hook to; '
        'add one by hand, then re-run',
      );
      return 1;
    }
    File('$repo/$_config').writeAsStringSync(body);
    say.writeln('wrote: $_hook');
  }
  if (!flags.contains('--fvm')) return 0;

  final version = await flutter();
  if (version == null) {
    // A guess would pin the repo to a number that nobody chose.
    warn.writeln('could not resolve latest stable Flutter; .fvmrc left alone');
    return 1;
  }
  final pin = '{\n  "flutter": "$version"\n}\n';
  if (_hasPubspec(Directory(repo)) && _readIf('$repo/.fvmrc') != pin) {
    File('$repo/.fvmrc').writeAsStringSync(pin);
    say.writeln('wrote: .fvmrc (flutter $version)');
  }
  return 0;
}

/// The utils repo is left out: its script at this path is the gate itself, and
/// the delegate there would call itself forever.
bool _needsDelegate(String repo, String script) =>
    !File('$repo/dep_freshness/check.py').existsSync() &&
    !Directory('$repo/dep_freshness_dart').existsSync() &&
    _readIf('$repo/$_delegate') != script;

/// [config] with [hook] at the end of its last `local` block; null without
/// one. At the end of the file it could land in the block of another repo.
///
/// Lines go in, nothing is parsed and written again: that drops the comments.
String? _withHook(String config, String hook) {
  final lines = (config.endsWith('\n') ? config : '$config\n').split('\n')
    ..removeLast();
  final local = lines.lastIndexWhere((line) => line.trimRight() == _localRepo);
  if (local < 0) return null;
  final next = lines.indexWhere((l) => l.startsWith('  - repo:'), local + 1);
  final block = hook.replaceFirst(RegExp(r'\n+$'), '').split('\n');
  lines.insertAll(next < 0 ? lines.length : next, ['', ...block]);
  return '${lines.join('\n')}\n';
}

String? _readIf(String path) => File(path).existsSync() ? _read(path) : null;

/// An unreadable file must not count as a missing one: it would be replaced.
String _read(String path) =>
    pythonReadText(path) ??
    (throw FileSystemException('cannot be read as UTF-8 text', path));

bool _hasPubspec(Directory folder) {
  final subfolders = <Directory>[];
  for (final entry in folder.listSync(followLinks: false)) {
    if (entry.path.endsWith('/pubspec.yaml')) return true;
    if (entry is Directory) subfolders.add(entry);
  }
  return subfolders.any(_hasPubspec);
}

Future<String?> _newestFlutter() async {
  final net = Net();
  try {
    return (await flutterLatest(net)).$1;
  } on Offline {
    return null;
  } finally {
    net.close();
  }
}

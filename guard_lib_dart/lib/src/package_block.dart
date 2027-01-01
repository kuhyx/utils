/// Stops pacman from installing a package until a day.
library;

import 'dart:convert';
import 'dart:io';

import 'package:guard_lib/src/conf.dart';
import 'package:guard_lib/src/file_guard.dart';
import 'package:guard_lib/src/tools.dart';
import 'package:guard_lib/src/unlock.dart';

/// What jq ends with when a file is not JSON.
const int _notJson = 5;

/// Far more days than anyone blocks; more would not fit a date.
const int _mostDays = 1000000;

String _hook(String name) => '$hooksHome/guard-lib-block-$name.hook';

int _now() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

Future<String> _date(int until, [List<String> format = const []]) async =>
    (await ask('date', ['-d', '@$until', ...format])).text;

final RegExp _digits = RegExp(r'^[0-9]+$');

/// `package-block start`: blocks a package under [name].
Future<void> start(String name, List<String> options) async {
  await requireName(name);
  const command = 'package-block start';
  final args = [...options];
  var package = '';
  var lockFile = '';
  var daysWord = '';
  final mount = <String>[];
  while (args.isNotEmpty) {
    switch (args.first) {
      case '--package':
        package = await takeValue(command, args);
      case '--lock-file':
        lockFile = await takeValue(command, args);
      case '--days':
        daysWord = await takeValue(command, args);
      case '--bind-mount':
        mount
          ..clear()
          ..add(args.removeAt(0));
      case final other:
        await die("$command: unknown argument '$other'");
    }
  }
  if (package.isEmpty) await die('$command: --package is required');
  if (lockFile.isEmpty) await die('$command: --lock-file is required');
  final days = _digits.hasMatch(daysWord) ? int.tryParse(daysWord) : null;
  if (days == null || days > _mostDays) {
    await die('$command: --days must be a positive integer');
  }
  await requireRoot();
  final conf = blockConf(name);
  if (FileSystemEntity.isFileSync(conf)) {
    await die("package-block instance '$name' already active (end it first)");
  }
  final full = await ask('realpath', ['-m', lockFile]);
  if (full.code != 0) throw Stop(full.code);
  lockFile = full.text;
  final startedAt = _now();
  final until = startedAt + days * 86400;
  makeFolder(folderOf(lockFile));
  final lock = {'started_at': startedAt, 'until': until, 'days': days};
  File(
    lockFile,
  ).writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(lock)}\n');
  await install('$name-lock', ['--target', lockFile, ...mount]);
  _register(name, package, lockFile);
  log(
    "package-block $name: started, blocking '$package' until "
    '${await _date(until, ['-Is'])}',
  );
  await say(
    "package-block '$name' active: '$package' blocked until "
    '${await _date(until)}',
  );
}

void _register(String name, String package, String lockFile) {
  makeFolder(blocksHome);
  File(blockConf(name)).writeAsStringSync(
    'PACKAGE="$package"\n'
    'LOCK_FILE="$lockFile"\n'
    'FILE_GUARD_NAME="$name-lock"\n',
  );
  makeFolder(hooksHome);
  File(_hook(name)).writeAsStringSync('''
[Trigger]
Operation = Install
Operation = Upgrade
Type = Package
Target = $package

[Action]
Description = guard-lib: package-block '$name' guarding $package
When = PreTransaction
Exec = $guardctl package-block check $name
AbortOnFail
''');
}

/// The second until which [lockFile] blocks, null when it names none.
int? _until(String lockFile) {
  final Object? value;
  try {
    final text = File(lockFile).readAsStringSync();
    final json = text.trim().isEmpty ? null : jsonDecode(text);
    if (json is! Map<String, Object?>?) throw const Stop(_notJson);
    value = json?['until'];
  } on FormatException {
    throw const Stop(_notJson);
  } on FileSystemException {
    throw const Stop(2);
  }
  final word = switch (value) {
    final int seconds => '$seconds',
    final String text => text.replaceFirst(RegExp(r'\n+$'), ''),
    _ => '',
  };
  return _digits.hasMatch(word) ? int.tryParse(word) : null;
}

/// `package-block check`, which the pacman hook calls: ends with code 1 while
/// the block lasts. What is not there blocks nothing.
Future<void> check(String name) async {
  final about = 'package-block $name:';
  if (!FileSystemEntity.isFileSync(blockConf(name))) {
    log(
      '$about WARNING check ran with no registered instance, allowing '
      '(fail-open)',
    );
    return;
  }
  final block = await loadBlock(name);
  if (!FileSystemEntity.isFileSync(block.lockFile)) {
    log('$about WARNING lock file missing, allowing (fail-open)');
    return;
  }
  final until = _until(block.lockFile);
  if (until == null) {
    log('$about WARNING lock file malformed, allowing (fail-open)');
    return;
  }
  final now = _now();
  if (now >= until) {
    log('$about lock expired ($until <= $now), allowing');
    return;
  }
  await warn(
    "guard-lib: '${block.package}' is blocked by package-block '$name' until "
    '${await _date(until)}.',
  );
  await warn(
    'guard-lib: this is intentional and cannot be lifted by a pacman '
    'transaction.',
  );
  log('$about BLOCKED transaction against ${block.package} (until $until)');
  throw const Stop(1);
}

/// `package-block status`.
Future<void> blockStatus(String name) async {
  final block = await loadBlock(name);
  await say('name: $name');
  await say('package: ${block.package}');
  await say('lock file: ${block.lockFile}');
  if (!FileSystemEntity.isFileSync(block.lockFile)) {
    await say('status: lock file missing');
    return;
  }
  final until = _until(block.lockFile);
  if (until == null) {
    await say('status: lock file malformed');
  } else if (_now() < until) {
    await say('status: active, blocked until ${await _date(until)}');
  } else {
    await say(
      'status: expired at ${await _date(until)} '
      "(run 'package-block end $name' to clean up)",
    );
  }
}

/// `package-block end`: pacman may install the package again.
Future<void> end(String name) async {
  await requireRoot();
  final block = await loadBlock(name);
  remove(_hook(name));
  await uninstall(block.fileGuard, []);
  remove(block.lockFile);
  remove(blockConf(name));
  log('package-block $name: ended (package=${block.package})');
  await say(
    "package-block '$name' ended; '${block.package}' is no longer blocked by "
    'guard-lib',
  );
}

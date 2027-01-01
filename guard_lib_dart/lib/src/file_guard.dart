/// Puts a guard on a file, and puts the file back when it changed.
library;

import 'dart:io';

import 'package:guard_lib/src/conf.dart';
import 'package:guard_lib/src/locks.dart';
import 'package:guard_lib/src/plugin.dart';
import 'package:guard_lib/src/tools.dart';

/// Puts the kept copy of [guard] back. With [trying], a failure is left to the
/// check that follows, which copies once more and then does stop.
Future<void> _restore(Guard guard, {bool trying = false}) async {
  await openTarget(guard);
  try {
    makeFolder(folderOf(guard.target));
  } on FileSystemException {
    if (!trying) rethrow;
  }
  final code = await copyFile(guard.canonical, guard.target);
  if (code != 0 && !trying) throw Stop(code);
  log(
    'file-guard ${guard.name}: restored ${guard.target} from canonical '
    '(drift/missing detected)',
  );
}

/// Keeps the target of [guard], as it is now, as the copy to go back to.
Future<void> takeCopy(Guard guard) async {
  makeFolder(folderOf(guard.canonical));
  await unlockFile(guard.canonical);
  final code = await copyFile(guard.target, guard.canonical);
  if (code != 0) throw Stop(code);
  await lockFile(guard.canonical);
  log('file-guard ${guard.name}: snapshotted ${guard.target} as new canonical');
}

/// The value after the option [args] starts with; it drops both.
Future<String> takeValue(String command, List<String> args) async {
  final option = args.removeAt(0);
  if (args.isEmpty) await die('$command: $option needs a value');
  return args.removeAt(0);
}

const List<String> _units = [
  'guard-file@.path',
  'guard-file@.service',
  'guard-bind-mount@.service',
];

Future<String> _fullPath(String path) async {
  final full = await ask('realpath', ['-m', path]);
  if (full.code != 0) throw Stop(full.code);
  return full.text;
}

/// `file-guard install`: starts to guard a file under [name].
Future<void> install(String name, List<String> options) async {
  await requireName(name);
  const command = 'file-guard install';
  final args = [...options];
  var target = '';
  var canonical = '';
  var plugin = '';
  var bindMount = false;
  final alsoWatch = <String>[];
  while (args.isNotEmpty) {
    switch (args.first) {
      case '--target':
        target = await takeValue(command, args);
      case '--canonical':
        canonical = await takeValue(command, args);
      case '--plugin':
        plugin = await takeValue(command, args);
      case '--also-watch':
        alsoWatch.add(await takeValue(command, args));
      case '--bind-mount':
        bindMount = true;
        args.removeAt(0);
      case final other:
        await die("$command: unknown argument '$other'");
    }
  }
  if (target.isEmpty) await die('$command: --target is required');
  target = await _fullPath(target);
  if (plugin.isNotEmpty) plugin = await _fullPath(plugin);
  await requireRoot();
  for (final unit in _units) {
    if (!FileSystemEntity.isFileSync('$systemdHome/$unit')) {
      await die(
        "missing $systemdHome/$unit - run guard-lib's install.sh first",
      );
    }
  }
  final conf = targetConf(name);
  if (FileSystemEntity.isFileSync(conf)) {
    await die(
      "file-guard instance '$name' already installed (uninstall it first)",
    );
  }
  if (canonical.isEmpty) canonical = '$confHome/canonical/$name';
  final guard = (
    name: name,
    target: target,
    canonical: canonical,
    bindMount: bindMount,
    bindMountWord: bindMount ? 'yes' : 'no',
    plugin: plugin,
    alsoWatch: alsoWatch.join(' '),
  );
  await _start(guard, conf, alsoWatch);
  await say("installed file-guard '$name' for $target");
}

Future<void> _start(Guard guard, String conf, List<String> alsoWatch) async {
  final name = guard.name;
  makeFolder(targetsHome);
  makeFolder(folderOf(guard.canonical));
  File(conf).writeAsStringSync(
    'TARGET="${guard.target}"\n'
    'CANONICAL="${guard.canonical}"\n'
    'BIND_MOUNT="${guard.bindMountWord}"\n'
    'PLUGIN="${guard.plugin}"\n'
    'ALSO_WATCH="${guard.alsoWatch}"\n',
  );
  if (!exists(guard.canonical)) {
    if (!exists(guard.target)) {
      await die(
        "file-guard install: target '${guard.target}' does not exist and no "
        'canonical to seed from',
      );
    }
    await takeCopy(guard);
  }
  final extra = '$systemdHome/guard-file@$name.path.d';
  makeFolder(extra);
  File('$extra/override.conf').writeAsStringSync(
    [
      '[Path]',
      for (final path in [guard.target, ...alsoWatch]) 'PathModified=$path',
      '',
    ].join('\n'),
  );
  await must('systemctl', ['daemon-reload']);
  await must('systemctl', ['enable', '--now', 'guard-file@$name.path']);
  if (guard.bindMount) {
    await must('systemctl', [
      'enable',
      '--now',
      'guard-bind-mount@$name.service',
    ]);
  }
  await enforce(name);
  log(
    'file-guard $name: installed (target=${guard.target} '
    'bind_mount=${guard.bindMountWord})',
  );
}

/// `file-guard enforce`: puts the file back if it changed, and locks it.
Future<void> enforce(String name) async {
  final guard = await loadGuard(name);
  await callPlugin(guard, 'pre_action');
  if (!exists(guard.target)) {
    if (!exists(guard.canonical)) {
      await die('cannot restore ${guard.target}: no canonical copy exists');
    }
    await _restore(guard, trying: true);
  }
  if (!await isValid(guard)) {
    if (exists(guard.canonical)) {
      await _restore(guard);
    } else {
      await callPlugin(guard, 'emergency_fix');
    }
    await callPlugin(guard, 'post_restore_action');
  } else if (!exists(guard.canonical)) {
    await takeCopy(guard);
  } else if (!sameBytes(guard.target, guard.canonical)) {
    await _restore(guard);
    await callPlugin(guard, 'post_restore_action');
  }
  await openTarget(guard);
  await lockAgain(guard);
  log('file-guard $name: enforce ok');
}

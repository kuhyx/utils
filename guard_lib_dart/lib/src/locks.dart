/// The two locks of a file: `chattr +i` and a mount that only reads.
library;

import 'package:guard_lib/src/conf.dart';
import 'package:guard_lib/src/tools.dart';

/// Takes the immutable flag off [path].
Future<void> unlockFile(String path) async {
  if (exists(path)) await hush('chattr', ['-i', '-a', path]);
}

/// Puts the immutable flag on [path].
Future<void> lockFile(String path) async {
  if (!exists(path)) return;
  if (await hush('chattr', ['+i', path]) != 0) {
    log('WARNING: chattr +i failed on $path (unsupported filesystem?)');
  }
}

Future<bool> _isMounted(String path) async =>
    await hush('mountpoint', ['-q', path]) == 0;

/// Takes the read-only mount off the target of a [guard] that has one. Under
/// it even `chattr` fails, so this comes before any change of the file.
Future<void> collapseMount(Guard guard) async {
  if (!guard.bindMount) return;
  for (var i = 0; i <= 20 && await _isMounted(guard.target); i++) {
    if (await hush('umount', ['-l', guard.target]) != 0) return;
  }
}

/// Mounts the target of [guard] over itself, read-only. Not the kept copy over
/// the target: then both would be one file, and there would be no copy.
Future<void> mountReadOnly(Guard guard) async {
  final target = guard.target;
  if (await _isMounted(target)) return;
  await must('mount', ['--bind', target, target]);
  await must('mount', ['-o', 'remount,ro,bind', target]);
  log('file-guard ${guard.name}: bind-mounted $target read-only');
}

/// Locks the target of [guard] again, with its mount if it has one.
Future<void> lockAgain(Guard guard) async {
  await lockFile(guard.target);
  if (guard.bindMount) await mountReadOnly(guard);
}

/// Opens the target of [guard] for a change.
Future<void> openTarget(Guard guard) async {
  await collapseMount(guard);
  await unlockFile(guard.target);
}

/// Copies [from] over [to] with its mode, owner and times.
Future<int> copyFile(String from, String to) =>
    show('cp', ['--preserve=mode,ownership,timestamps', from, to]);

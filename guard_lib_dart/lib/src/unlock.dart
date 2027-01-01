/// Opens a guarded file for a while, or for good.
library;

import 'dart:convert';
import 'dart:io';

import 'package:guard_lib/src/conf.dart';
import 'package:guard_lib/src/file_guard.dart';
import 'package:guard_lib/src/locks.dart';
import 'package:guard_lib/src/plugin.dart';
import 'package:guard_lib/src/tools.dart';

String _watcher(String name) => 'guard-file@$name.path';

/// Stops the watcher of [name]. It must be first: `chattr` alone wakes it, and
/// it would lock the file again under the hands of the editor.
Future<void> _stopWatcher(String name) =>
    hush('systemctl', ['stop', _watcher(name)]);

Future<void> _startWatcher(String name) =>
    hush('systemctl', ['start', _watcher(name)]);

/// One line of stdin, null when it ends before the line does. It takes no byte
/// more than that: the rest is for the editor.
String? _readLine() {
  final bytes = <int>[];
  for (;;) {
    final byte = stdin.readByteSync();
    if (byte < 0) return null;
    if (byte == 0x0A) return utf8.decode(bytes, allowMalformed: true);
    bytes.add(byte);
  }
}

Future<List<int>> _bytes(String path) async {
  try {
    return File(path).readAsBytesSync();
  } on FileSystemException {
    throw const Stop(1);
  }
}

Future<String> _user() async {
  final user = Platform.environment['SUDO_USER'] ?? '';
  return user.isNotEmpty ? user : (await ask('whoami', [])).text;
}

final RegExp _blanks = RegExp(r'[ \t\n]+');
final RegExp _outerBlanks = RegExp(r'^[ \t]+|[ \t]+$');

/// `file-guard unlock`: a reason, 45 seconds, the editor, and locked again.
Future<void> unlock(String name) async {
  await requireRoot();
  final guard = await loadGuard(name);
  final target = guard.target;
  await checkPlugin(guard);
  await say("About to unlock file-guard '$name' ($target) for editing.");
  if (stdin.hasTerminal) {
    stderr.write('Reason for unlocking: ');
    await stderr.flush();
  }
  final line = _readLine();
  if (line == null) throw const Stop(1);
  final reason = line.replaceAll(_outerBlanks, '');
  if (reason.isEmpty) await die('a reason is required');
  log('file-guard $name: UNLOCK requested by ${await _user()}: $reason');
  await say('Unlocking in 45s (Ctrl-C to abort)...');
  await must('sleep', ['45']);
  await _stopWatcher(name);
  await openTarget(guard);
  log('file-guard $name: unlocked for editing');

  final before = await _bytes(target);
  final editor = (Platform.environment['EDITOR'] ?? '')
      .split(_blanks)
      .where((word) => word.isNotEmpty)
      .toList();
  if (editor.isEmpty) editor.add('vi');
  await must(editor.first, [...editor.skip(1), target]);
  final after = await _bytes(target);
  await _take(guard, changed: base64.encode(before) != base64.encode(after));

  await lockAgain(guard);
  await _startWatcher(name);
  log('file-guard $name: re-locked after edit');
  await say("Re-locked '$name'.");
}

/// Keeps the edit of [guard], or puts the kept copy back.
Future<void> _take(Guard guard, {required bool changed}) async {
  final name = guard.name;
  if (!changed) {
    log('file-guard $name: no content change');
    return;
  }
  if (!await isValid(guard)) {
    await warn(
      "New content fails this instance's validate() check - reverting your "
      'edit; canonical unchanged.',
    );
    log(
      'file-guard $name: edit REJECTED (failed validate), reverting to '
      'canonical',
    );
    if (!exists(guard.canonical)) return;
    final code = await copyFile(guard.canonical, guard.target);
    if (code != 0) throw Stop(code);
    return;
  }
  // Else the watcher sees the edit as drift and takes it back.
  log('file-guard $name: content changed, updating canonical');
  await unlockFile(guard.canonical);
  final code = await copyFile(guard.target, guard.canonical);
  if (code != 0) throw Stop(code);
  await lockFile(guard.canonical);
}

/// `file-guard uninstall`: the file is a plain file again.
Future<void> uninstall(String name, List<String> options) async {
  for (final option in options) {
    if (option != '--keep-canonical') {
      await die("file-guard uninstall: unknown argument '$option'");
    }
  }
  final keep = options.isNotEmpty;
  await requireRoot();
  final guard = await loadGuard(name);
  await hush('systemctl', ['disable', '--now', _watcher(name)]);
  await hush('systemctl', [
    'disable',
    '--now',
    'guard-bind-mount@$name.service',
  ]);
  final extra = Directory('$systemdHome/${_watcher(name)}.d');
  if (extra.existsSync()) extra.deleteSync(recursive: true);
  await must('systemctl', ['daemon-reload']);
  await openTarget(guard);
  if (!keep) {
    await unlockFile(guard.canonical);
    remove(guard.canonical);
  }
  remove(targetConf(name));
  log('file-guard $name: uninstalled (keep_canonical=${keep ? 1 : 0})');
  await say("uninstalled file-guard '$name'");
}

/// `file-guard status`.
Future<void> status(String name) async {
  final guard = await loadGuard(name);
  String orNone(String value) => value.isEmpty ? '<none>' : value;
  await say('name: $name');
  await say('target: ${guard.target}');
  await say('canonical: ${guard.canonical}');
  await say('bind_mount: ${guard.bindMountWord}');
  await say('plugin: ${orNone(guard.plugin)}');
  await say('also_watch: ${orNone(guard.alsoWatch)}');
  if (exists(guard.target)) {
    final listed = await ask('lsattr', [guard.target], quiet: true);
    if (listed.code != 0) throw Stop(listed.code);
    final attrs = listed.text.trimLeft().split(_blanks).first;
    await say('target attrs: ${attrs.isEmpty ? 'unknown' : attrs}');
  } else {
    await say('target: MISSING');
  }
  final state = await ask('systemctl', [
    'is-active',
    _watcher(name),
  ], quiet: true);
  await say('path unit: ${state.text.isEmpty ? 'unknown' : state.text}');
}

/// `file-guard pacman-unlock`: opens the file for a pacman run, without words.
Future<void> pacmanUnlock(String name) async {
  final guard = await loadGuard(name);
  await _stopWatcher(name);
  await openTarget(guard);
  log('file-guard $name: pacman-unlock (pre-transaction)');
}

/// `file-guard pacman-relock`: checks and locks the file after the pacman run.
Future<void> pacmanRelock(String name) async {
  await enforce(name);
  await _startWatcher(name);
  log('file-guard $name: pacman-relock (post-transaction)');
}

/// `file-guard sync`: for a program that changed the file with good reason.
/// What the file holds now is the copy to go back to.
Future<void> syncCopy(String name) async {
  final guard = await loadGuard(name);
  await takeCopy(guard);
  await openTarget(guard);
  await lockAgain(guard);
  await _startWatcher(name);
  log('file-guard $name: synced canonical to current content');
}

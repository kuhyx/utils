/// Brings folders and repos of this PC into the guests.
library;

import 'dart:io';

import 'package:vmbox/src/box.dart';
import 'package:vmbox/src/ssh.dart';
import 'package:vmbox/src/tools.dart';

/// Where the guests see the share folder.
const String _mount = '/mnt/hostrepo';

String _nameOf(String path) =>
    path.replaceFirst(RegExp(r'/+$'), '').split('/').last;

Future<bool> _isMounted(String folder) async =>
    await show('mountpoint', ['-q', folder]) == 0;

/// `vm share`: a read-only bind mount. A link would point nowhere in a guest.
Future<void> share(Settings settings, List<String> args) async {
  final given = args.isEmpty ? '' : args.first;
  if (given.isEmpty) await die('usage: vm share <host-path>');
  if (!Directory(given).existsSync()) await die('no such directory: $given');
  final from = Directory(given).resolveSymbolicLinksSync();
  final name = _nameOf(from);
  final to = '${settings.share}/$name';
  await must('install', ['-d', '-m', '755', to]);
  if (await _isMounted(to)) {
    await ok('$name is already shared');
    return;
  }
  if (await show('sudo', ['mount', '--bind', from, to]) != 0) {
    await die('bind mount failed (needs sudo once per boot)');
  }
  // A bind mount takes `ro` only in a second step.
  if (await show('sudo', ['mount', '-o', 'remount,ro,bind', to]) != 0) {
    await warn(
      'could not remount read-only -- the guest mount is still ro via 9p',
    );
  }
  await ok('shared $from -> sandboxes see it at $_mount/$name (read-only)');
}

/// `vm unshare`.
Future<void> unshare(Settings settings, List<String> args) async {
  final name = args.isEmpty ? '' : args.first;
  if (name.isEmpty) await die('usage: vm unshare <name>');
  final folder = '${settings.share}/$name';
  if (!await _isMounted(folder)) {
    await ok('$name is not shared');
    return;
  }
  if (await show('sudo', ['umount', folder]) != 0) await die('umount failed');
  await show('rmdir', [folder], err: false);
  await ok('unshared $name');
}

/// `vm repo`: the last commit, or with `--worktree` the files as they are.
Future<void> bringRepo(Settings settings, List<String> args) async {
  if (args.length < 2 || args[0].isEmpty || args[1].isEmpty) {
    await die('usage: vm repo <name> <host-path> [--worktree]');
  }
  final box = await Box.existing(settings, args);
  final name = box.name;
  final from = args[1];
  final asIs = args.length > 2 && args[2] == '--worktree';
  if (!Directory(from).existsSync()) await die('no such directory: $from');
  final repo = _nameOf(from);
  if (!box.isRunning) await die("sandbox '$name' is not running");

  final isRepo = Directory('$from/.git').existsSync();
  const quiet = ['diff', '--quiet'];
  if (isRepo && await show('git', ['-C', from, ...quiet], err: false) != 0) {
    await warn('host repo has uncommitted changes');
    if (!asIs) {
      await warn(
        '  mode=clone tests HEAD, NOT those edits (use --worktree for them)',
      );
    }
  }

  if (asIs) {
    await log(
      "Copying $repo into '$name' "
      '(working tree, including uncommitted edits)',
    );
    final command =
        "rsync -a --exclude .git --filter=':- .gitignore' "
        '$_mount/$repo/ ~/$repo/';
    if (await box.ssh([command]) != 0) await die('rsync failed');
    await ok('$repo copied (working-tree state)');
    return;
  }

  if (!isRepo) await die('$from is not a git repo (use --worktree instead)');
  await log("Cloning $repo into '$name' (HEAD, reproducible)");
  final command =
      'rm -rf ~/$repo && '
      'git clone --no-hardlinks -q $_mount/$repo ~/$repo';
  if (await box.ssh([command]) != 0) await die('clone failed');
  final head = await box.sshAsk([
    'git -C ~/$repo rev-parse --short HEAD',
  ], quiet: true);
  if (head.code != 0) throw Stop(head.code);
  await ok('$repo cloned at ${head.text} (committed state)');
}

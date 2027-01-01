/// The command line of `vm`.
library;

import 'dart:io';

import 'package:vmbox/src/base.dart';
import 'package:vmbox/src/box.dart';
import 'package:vmbox/src/desktop.dart';
import 'package:vmbox/src/hibernate.dart';
import 'package:vmbox/src/launch.dart';
import 'package:vmbox/src/overlay.dart';
import 'package:vmbox/src/qmp.dart';
import 'package:vmbox/src/repo.dart';
import 'package:vmbox/src/run.dart';
import 'package:vmbox/src/ssh.dart';
import 'package:vmbox/src/tools.dart';
import 'package:vmbox/src/usage.dart';
import 'package:vmbox/src/wake.dart';

/// Runs `vm` with [args] and gives its exit code.
Future<int> runVm(List<String> args) async {
  if (args.length == 3 && args.first == recordCommand) {
    return await record(args[1], args[2]);
  }
  try {
    return await _run(
          Settings(Platform.environment),
          args.isEmpty ? '' : args.first,
          args.skip(1).toList(),
        ) &
        255;
  } on Stop catch (stop) {
    return stop.code & 255;
  } on QmpError catch (error) {
    await complain('$error');
    return 1;
  } on FileSystemException catch (error) {
    final why = error.osError?.message ?? error.message;
    await complain('${error.path}: $why');
    return 1;
  }
}

const Set<String> _needsHost = {
  'build', 'new', 'run', 'start', 'wake', 'hibernate-setup', 'lightdm', //
  'shim',
};

Future<int> _run(Settings settings, String command, List<String> args) async {
  if (_needsHost.contains(command)) await requireHost(settings);
  Future<Box> box() => Box.existing(settings, args);
  switch (command) {
    case 'run':
      return await runIn(settings, args);
    case 'wake':
      return await wake(settings, args);
    case 'ssh':
      return await _shell(await box(), args.sublist(1));
    case 'build':
      await build(settings, args);
    case 'new':
      await newBox(settings, args);
    case 'reset':
      await (await box()).reset();
    case 'rm':
      await (await box()).delete();
    case 'start':
      await (await box()).start();
    case 'hibernate-setup':
      await setUpHibernate(settings, args);
    case 'grow':
      await _grow(await box());
    case 'scp':
      await _copy(settings, args);
    case 'screenshot':
      await screenshot(settings, args);
    case 'lightdm':
      await useLightdm(settings, args);
    case 'shim':
      await shim(settings, args);
    case 'repo':
      await bringRepo(settings, args);
    case 'share':
      await share(settings, args);
    case 'unshare':
      await unshare(settings, args);
    case 'list' || 'ls':
      await _list(settings);
    case '-h' || '--help' || 'help' || '':
      await put(usage);
    default:
      await die("unknown command '$command' (try: vm --help)");
  }
  return 0;
}

Future<int> _shell(Box box, List<String> command) async {
  if (!box.isRunning) {
    await log("Sandbox '${box.name}' is not running; starting it");
    await box.boot(120);
  }
  return await show('ssh', ['-t', ...await box.sshWords(command)]);
}

Future<void> _copy(Settings settings, List<String> args) async {
  if (args.length < 3 || args.take(3).any((word) => word.isEmpty)) {
    await die('usage: vm scp <name> <host-src> <guest-dest>');
  }
  final box = await Box.existing(settings, args);
  final name = box.name;
  final from = args[1];
  final to = args[2];
  if (FileSystemEntity.typeSync(from) == FileSystemEntityType.notFound) {
    await die('no such file: $from');
  }
  if (!box.isRunning) {
    await die(
      "sandbox '$name' is not running (start it with: vm run $name true)",
    );
  }
  if (await box.copyIn(from, to) != 0) await die('copy failed');
  await ok('copied $from -> $name:$to');
}

/// Stretches the root of the guest over a disk that is larger than the base.
/// It is partition 3, the last one, with btrfs.
Future<void> _grow(Box box) async {
  final name = box.name;
  if (!box.isRunning) {
    await die("sandbox '$name' is not running (start it with: vm start $name)");
  }
  // growpart ends with 1 when there is nothing to do.
  const command =
      'sudo growpart /dev/vda 3 || true; '
      'sudo btrfs filesystem resize max / && df -h / | tail -1';
  if (await box.ssh([command]) != 0) {
    await die('could not grow the root filesystem');
  }
  await ok("sandbox '$name' root filesystem covers the whole disk");
}

Future<void> _list(Settings settings) async {
  if (!Directory(settings.vmsDir).existsSync()) {
    await say('no sandboxes yet (create one: vm new <name>)');
    return;
  }
  Future<void> row(String name, String state, String firmware, String rtc) =>
      say(
        '${name.padRight(20)} ${state.padRight(12)} '
        '${firmware.padRight(6)} $rtc',
      );
  String or(String? value, String other) =>
      value == null || value.isEmpty ? other : value;

  await row('NAME', 'STATE', 'FW', 'RTC');
  final names = sandboxNames(settings);
  for (final name in names) {
    final box = Box(settings, name);
    await row(
      name,
      box.isRunning ? 'running' : 'stopped',
      or(box.get('firmware'), 'bios'),
      or(box.get('rtc'), '-'),
    );
  }
  if (names.isEmpty) await say('(none)');
}

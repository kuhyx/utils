/// Makes, resets and deletes sandboxes.
///
/// The disk of a sandbox is a thin overlay on the sealed base image, so a new
/// one costs a moment and 200 KB.
library;

import 'dart:io';

import 'package:vmbox/src/box.dart';
import 'package:vmbox/src/firmware.dart';
import 'package:vmbox/src/profile.dart';
import 'package:vmbox/src/tools.dart';

/// Deletes the files at [paths] that are there.
Future<void> remove(List<String> paths) => must('rm', ['-f', ...paths]);

/// Ends the program unless the base image is as `vm build` left it.
///
/// One start of the base itself would break every overlay on it.
Future<void> verifyBase(Settings settings) async {
  if (!File(settings.baseImage).existsSync()) {
    await die('no base image -- build it first with: vm build');
  }
  final sum = File(settings.baseSum);
  if (!sum.existsSync()) {
    await die(
      'base image has no checksum sidecar -- rebuild with: vm build --force',
    );
  }
  final expected = sum.readAsStringSync().replaceFirst(RegExp(r'\n+$'), '');
  final actual = await hashOf(settings.baseImage);
  if (expected == actual) return;
  await die(
    'BASE IMAGE MODIFIED -- every existing sandbox is now unreliable.\n'
    '  expected $expected\n'
    '  actual   $actual\n'
    'Rebuild with: vm build --force',
  );
}

/// The folders of the sandboxes, sorted by name.
List<String> sandboxNames(Settings settings) {
  final folder = Directory(settings.vmsDir);
  if (!folder.existsSync()) return const [];
  return [
    for (final entry in folder.listSync())
      if (entry is Directory && !entry.path.contains('/.', folder.path.length))
        entry.path.split('/').last,
  ]..sort();
}

/// The lowest free number; the ssh port and the peer address follow from it.
Future<int> _freeIndex(Settings settings) async {
  final used = {
    for (final name in sandboxNames(settings)) Box(settings, name).get('index'),
  };
  for (var index = 1; index < 200; index++) {
    if (!used.contains('$index')) return index;
  }
  return await die('no free sandbox slots (200 in use?)');
}

/// `vm new`.
Future<void> newBox(Settings settings, List<String> args) async {
  final box = await Box.named(settings, args);
  var rtc = '';
  var firmware = 'bios';
  var profile = '';
  final rest = args.skip(1).iterator;
  String next() => rest.moveNext() ? rest.current : '';
  while (rest.moveNext()) {
    switch (rest.current) {
      case '--rtc':
        rtc = next();
        if (rtc.isEmpty) await die('--rtc needs a timestamp');
      case '--uefi':
        firmware = 'uefi';
      case '--profile':
        profile = next();
        await checkProfile(settings, profile);
      case final other:
        await die("unknown option for 'vm new': $other");
    }
  }

  final name = box.name;
  if (box.exists) {
    await die("sandbox '$name' already exists (reset it with: vm reset $name)");
  }
  await verifyBase(settings);
  final uefi = firmware == 'uefi';
  // A missing file ends this before anything is made.
  if (uefi) await firmwareFile(settings, 'executable');

  await must('install', ['-d', '-m', '755', box.dir]);
  final index = await _freeIndex(settings);
  final port = settings.sshPortBase + index;
  await box.set('index', '$index');
  await box.set('ssh_port', '$port');
  await box.set('created', isoSeconds(DateTime.now()));
  // Each start is a new qemu, so the clock must last in the notes.
  if (rtc.isNotEmpty) await box.set('rtc', rtc);
  await box.set('firmware', firmware);
  if (uefi) await box.newEfiVars();
  // Before the disk: the profile says how large it is.
  if (profile.isNotEmpty) await box.set('profile', profile);
  await box.newDisk();
  final extra = profile.isEmpty ? '' : ', profile $profile';
  await ok(
    "sandbox '$name' ready ($firmware$extra) "
    '(ssh port $port, peer ${settings.guestSubnet}.$index)',
  );
}

/// [time] as `date -Is` writes it.
String isoSeconds(DateTime time) {
  final offset = time.timeZoneOffset;
  String two(int number) => '${number.abs()}'.padLeft(2, '0');
  final sign = offset.isNegative ? '-' : '+';
  return '${time.toIso8601String().substring(0, 19)}'
      '$sign${two(offset.inHours)}:${two(offset.inMinutes % 60)}';
}

/// The life of a sandbox.
extension BoxLife on Box {
  /// Gives the sandbox an empty overlay. It may be larger than the base; the
  /// guest sees that only after `vm grow`.
  Future<void> newDisk() async {
    await remove([overlay]);
    final size = profiled('disk_gb');
    await must('qemu-img', [
      ...['create', '-q', '-f', 'qcow2', '-F', 'qcow2'],
      ...['-b', settings.baseImage, overlay],
      if (size != null) '${size}G',
    ]);
    final chain = await ask('qemu-img', ['info', '--backing-chain', overlay]);
    if (chain.code != 0 || !chain.text.contains(settings.baseImage)) {
      await die('overlay backing chain does not reference the base image');
    }
  }

  /// `vm reset`.
  Future<void> reset() async {
    await verifyBase(settings);
    if (isRunning) await stopNow();
    // A qemu that still holds the old disk would leave the next start with a
    // half detached file.
    final number = qemuPid;
    await waitWhile(() => isAlive(number), 30);

    await newDisk();
    // The guest writes to its UEFI memory too.
    if (File(efiVars).existsSync()) {
      await remove([efiVars]);
      await newEfiVars();
    }
    await remove([for (final file in serials) file.path, events, pidFile]);
    await ok("sandbox '$name' reset to pristine");
  }

  /// Ends its qemu: 20 seconds to go, then by force.
  Future<void> stopNow() async {
    final number = qemuPid;
    if (number == null) return;
    await log("Stopping running sandbox '$name'");
    Process.killPid(number);
    await waitWhile(() => isAlive(number), 20);
    if (isAlive(number)) Process.killPid(number, ProcessSignal.sigkill);
  }

  /// `vm rm`.
  Future<void> delete() async {
    if (isRunning) await stopNow();
    await must('rm', ['-rf', dir]);
    await ok("sandbox '$name' deleted");
  }
}

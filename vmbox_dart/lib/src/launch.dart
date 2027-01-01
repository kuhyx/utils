/// Starts the qemu of a sandbox, with everything the verdict needs: the event
/// recorder, a serial log for this boot, and pvpanic to tell a panic.
library;

import 'dart:io';

import 'package:vmbox/src/box.dart';
import 'package:vmbox/src/firmware.dart';
import 'package:vmbox/src/overlay.dart';
import 'package:vmbox/src/profile.dart';
import 'package:vmbox/src/ssh.dart';
import 'package:vmbox/src/tools.dart';

/// The hidden command of this program that records QMP events.
const String recordCommand = '--record';

/// The link between two sandboxes: 1 and 2, 3 and 4, and so on.
///
/// Two UDP ports, because `mcast=` and a socket hub both drop every frame on
/// this PC. An odd [index] has its peer above it, an even one below it; a
/// wrong peer looks like a broken network and no log says why.
String peerLink(int base, int index) {
  final peer = index.isOdd ? index + 1 : index - 1;
  return 'dgram,id=net1,local.type=inet,local.host=127.0.0.1,'
      'local.port=${base + index},remote.type=inet,remote.host=127.0.0.1,'
      'remote.port=${base + peer}';
}

/// The folder [path] for a guest, read-only, as qemu's `-virtfs` takes it.
String sharedFolder(String path, String tag, String model) =>
    'local,path=$path,mount_tag=$tag,security_model=$model,readonly=on';

/// Starts a sandbox.
extension BoxLaunch on Box {
  /// The disk for qemu. Without `discard=unmap` qemu ignores the TRIM of the
  /// guest and the overlay keeps every block that was ever written.
  String get driveWord =>
      'file=$overlay,if=virtio,format=qcow2,'
      'discard=unmap,detect-zeroes=unmap$driveLimits';

  /// Starts the sandbox if it does not run yet. Gives the number of the
  /// serial log of this boot.
  Future<int> launch() async {
    await require();
    if (isRunning) {
      await log("sandbox '$name' is already running");
      return nextSerial() - 1;
    }
    await verifyBase(settings);

    final port = await sshPort();
    final index = int.tryParse(get('index') ?? '');
    if (index == null) await die("sandbox '$name' has no index in meta");
    final number = nextSerial();
    final serialLog = serial(number);
    await must('install', ['-d', '-m', '755', settings.share]);
    if (_real(overlay) == _real(settings.baseImage)) {
      await die('refusing to boot the base image directly');
    }
    await remove([qmp]);

    final noted = get('rtc') ?? '';
    final rtc =
        settings.get('VMBOX_RTC_ONCE') ?? (noted.isEmpty ? null : noted);
    final watchdog = settings.get('VMBOX_WATCHDOG_ACTION');
    final cores = profiled('smp') ?? settings.get('VMBOX_SMP') ?? '4';
    final memory = profiled('mem_mb') ?? settings.get('VMBOX_MEM') ?? '4096';
    final mac = index.toRadixString(16).padLeft(2, '0');
    await _start(serialLog, [
      ...['-name', 'vmbox-$name'],
      ...['-machine', 'q35,accel=kvm', '-cpu', profiled('cpu') ?? 'host'],
      ...['-smp', cores, '-m', memory],
      ...['-drive', driveWord],
      ...['-netdev', 'user,id=net0,hostfwd=tcp:127.0.0.1:$port-:22'],
      ...['-device', 'virtio-net-pci,netdev=net0'],
      ...['-netdev', peerLink(settings.hubPort, index)],
      ...['-device', 'virtio-net-pci,netdev=net1,mac=52:54:00:be:ef:$mac'],
      '-virtfs',
      // Read-only, and only the share folder: the home folder would hand the
      // guest the keys in ~/.ssh.
      sharedFolder(settings.share, 'hostrepo', 'mapped-xattr'),
      ...['-display', 'none', '-device', 'virtio-vga'],
      ...['-chardev', 'file,id=ser0,path=$serialLog,append=on'],
      ...['-serial', 'chardev:ser0'],
      // A console of its own, so that it never mixes with the log.
      ...['-chardev', 'socket,id=ser1,path=$console,server=on,wait=off'],
      ...['-serial', 'chardev:ser1'],
      ...['-qmp', 'unix:$qmp,server=on,wait=off'],
      ...['-qmp', 'unix:$control,server=on,wait=off'],
      ...['-device', 'pvpanic'],
      // A reset is then the event SHUTDOWN(guest-reset).
      '-no-reboot',
      ...['-action', 'panic=pause'],
      ...['-pidfile', pidFile],
      if (rtc != null) ...['-rtc', 'base=$rtc'],
      if (watchdog != null) ...['-action', 'watchdog=$watchdog'],
      ...await firmwareWords(),
    ]);
    return number;
  }

  /// [launch], and then the guest must answer within [seconds].
  Future<int> boot([int seconds = 150]) async {
    final number = await launch();
    await needSsh(seconds);
    return number;
  }

  /// `vm start`.
  Future<void> start() async {
    if (isRunning) {
      await log("sandbox '$name' is already running");
      return;
    }
    await boot(settings.number('VMBOX_START_TIMEOUT', 150));
    await trim();
    await ok("sandbox '$name' is up");
  }

  Future<void> _start(String log, List<String> words) async {
    final errors = '$log.qemu-stderr';
    await Process.start('sh', [
      ...['-c', r'err=$1; shift; exec "$@" 2>>"$err"', 'sh', errors],
      ...await cpuWrap(),
      'qemu-system-x86_64',
      ...words,
    ], mode: ProcessStartMode.detached);

    // The recorder comes before the guest can do anything.
    for (var tries = 0; tries < 100 && !isSocket(qmp); tries++) {
      await sleep(0.1);
    }
    if (!isSocket(qmp)) {
      await die('qemu did not create a QMP socket -- see $errors');
    }
    final script = Platform.script.toFilePath();
    await Process.start(Platform.resolvedExecutable, [
      if (script.endsWith('.dart')) script,
      ...[recordCommand, qmp, events],
    ], mode: ProcessStartMode.detached);
  }
}

String _real(String path) {
  try {
    return File(path).resolveSymbolicLinksSync();
  } on FileSystemException {
    return path;
  }
}

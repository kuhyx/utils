/// `vm build`: the base image that every sandbox stands on.
library;

import 'dart:io';

import 'package:vmbox/src/box.dart';
import 'package:vmbox/src/launch.dart';
import 'package:vmbox/src/overlay.dart';
import 'package:vmbox/src/ssh.dart';
import 'package:vmbox/src/tools.dart';

const String _image =
    'https://geo.mirror.pkgbuild.com/images/latest/'
    'Arch-Linux-x86_64-cloudimg.qcow2';

/// `vm build`.
Future<void> build(Settings settings, List<String> args) async {
  final again = args.isNotEmpty && args.first == '--force';
  if (File(settings.baseImage).existsSync() && !again) {
    await die('base image already exists -- rebuild with: vm build --force');
  }
  final cloud = '${settings.baseDir}/cloudimg.qcow2';
  await _fetch(settings, cloud);

  final disk = '${settings.baseDir}/building.qcow2';
  await remove([disk]);
  await must('cp', ['--reflink=auto', cloud, disk]);
  final size = settings.get('BASE_DISK_SIZE') ?? '20G';
  await must('qemu-img', ['resize', '-q', disk, size]);

  await _Builder(settings, disk).provision();
  await _seal(settings, disk);
  await _smokeTest(settings);
  await say('');
  await ok('Done. Create a sandbox with: vm new demo');
}

Future<void> _fetch(Settings settings, String to) async {
  if (File(to).existsSync()) {
    await log('Cloud image present, skipping download');
    return;
  }
  await must('install', ['-d', '-m', '755', settings.baseDir]);
  await log('Downloading Arch cloud image (~531 MB)');
  final part = '$to.tmp';
  final sums = '$to.SHA256';
  await must('curl', ['-fL', '--progress-bar', '-o', part, _image]);
  await must('curl', ['-fsSL', '-o', sums, '$_image.SHA256']);
  final expected = File(sums).readAsStringSync().trim().split(' ').first;
  final actual = await hashOf(part);
  if (expected != actual) {
    await die(
      'checksum mismatch -- refusing to use image '
      '(expected $expected, got $actual)',
    );
  }
  File(part).renameSync(to);
  await ok('cloud image verified');
}

Future<void> _seal(Settings settings, String disk) async {
  final base = settings.baseImage;
  await log('Sealing base image');
  await must('mv', [disk, base]);
  await must('chmod', ['444', base]);
  File(settings.baseSum).writeAsStringSync('${await hashOf(base)}\n');
  await ok('base sealed: $base (${await sizeOf(base)})');
}

/// Boots a new sandbox on the sealed image: most faults show only there.
Future<void> _smokeTest(Settings settings) async {
  await log('Smoke-testing the sealed image (boots a throwaway sandbox)');
  final box = Box(settings, 'vmbox-smoke');
  if (box.exists) await hushed(box.delete, errors: true);
  await hushed(() => newBox(settings, [box.name]));
  await box.launch();
  if (await box.waitForSsh(180) && await box.ssh(['true'], err: false) == 0) {
    await ok('smoke test passed: a fresh sandbox boots and accepts ssh');
    await hushed(box.delete, errors: true);
    return;
  }
  await warn('SMOKE TEST FAILED -- the sealed image boots but is unreachable.');
  await warn('Serial log: ${box.serial(0)}');
  await warn(
    'Debug it with the serial console (root autologin is enabled there).',
  );
  // Its serial log is the only trace of the fault.
  await warn(
    "keeping sandbox 'vmbox-smoke' so its logs survive; "
    'remove it with: vm rm vmbox-smoke',
  );
  await die('refusing to ship an unreachable base image');
}

/// Installs the programs into [disk] in a machine of its own.
class _Builder {
  _Builder(this.settings, this.disk);

  final Settings settings;
  final String disk;

  /// The port of ssh; the machine is no sandbox yet.
  late final String port = settings.get('BUILD_SSH_PORT') ?? '2222';
  late final String serial = '${settings.baseDir}/build.log';
  late final String user = settings.guestUser;
  final Directory work = Directory.systemTemp.createTempSync('vmbox-build.');
  Process? qemu;
  bool _isUp = false;

  Future<void> provision() async {
    // Ctrl-C ends this program at once, and the machine must go with it.
    final stop = ProcessSignal.sigint.watch().listen((_) {
      _cleanUp();
      exit(130);
    });
    try {
      await _provision();
    } finally {
      await stop.cancel();
      _cleanUp();
    }
  }

  void _cleanUp() {
    if (_isUp) qemu?.kill();
    if (work.existsSync()) work.deleteSync(recursive: true);
  }

  Future<void> _provision() async {
    await remove([serial]);
    await _ensureKey(settings);
    final seed = '${work.path}/seed.iso';
    await _buildSeed(settings, work.path, seed);
    final cache = await _packageCache();

    await log('Booting image for provisioning');
    final process = qemu = await open(
      'qemu-system-x86_64',
      [
        ...['-machine', 'q35,accel=kvm', '-cpu', 'host'],
        ...['-smp', '4', '-m', '4096'],
        ...['-drive', 'file=$disk,if=virtio,format=qcow2'],
        ...['-drive', 'file=$seed,if=virtio,format=raw,readonly=on'],
        ...['-netdev', 'user,id=net0,hostfwd=tcp:127.0.0.1:$port-:22'],
        ...['-device', 'virtio-net-pci,netdev=net0'],
        ...cache,
        ...['-display', 'none'],
        ...['-chardev', 'file,id=ser0,path=$serial,append=on'],
        ...['-serial', 'chardev:ser0', '-no-reboot'],
      ],
      closed: true,
      out: false,
      err: false,
    );
    _isUp = true;
    process.exitCode.then((_) => _isUp = false).ignore();

    await _phase(
      'Waiting for the provisioning guest to come up',
      'PHASE first-boot',
      () async {
        if (!await _waitForSsh()) {
          await die('guest never became reachable -- see $serial');
        }
      },
    );
    await _phase(
      'Provisioning guest (installs Xorg/i3 + dev tools)',
      'PHASE provision',
      () async {
        for (final script in const [
          'provision.sh',
          'vmbox-x11.sh',
          'provision-desktop.sh',
        ]) {
          await must('scp', _copyWords(script));
        }
        final command =
            'chmod +x /tmp/provision.sh /tmp/provision-desktop.sh && '
            "sudo /tmp/provision.sh '$user'";
        if (await _ssh([command]) != 0) {
          await die('provisioning failed -- see $serial');
        }
      },
    );

    // cloud-init must not run again in a sandbox: it would undo the image.
    await _ssh(['sudo touch /etc/cloud/cloud-init.disabled']);
    const unit = '/etc/systemd/system/multi-user.target.wants/sshd.service';
    if (await _ssh(['test -e $unit']) != 0) {
      await die(
        'sshd.service is not enabled in the image '
        '-- guests would be unreachable',
      );
    }
    await ok('verified: sshd.service will start on boot');

    await log('Shutting the build VM down cleanly');
    await _ssh(['sudo systemctl poweroff'], out: false, err: false);
    await waitWhile(() => _isUp, 120);
    if (_isUp) {
      await warn('build VM did not stop; forcing');
      process.kill();
    }
    await ok('provisioning complete');
  }

  /// The package cache of this PC for the guest: it saves most downloads.
  Future<List<String>> _packageCache() async {
    final cache =
        settings.get('VMBOX_HOST_PKG_CACHE') ?? '/var/cache/pacman/pkg';
    if (!Directory(cache).existsSync()) {
      await warn(
        'no host pacman cache at $cache -- packages will be downloaded',
      );
      return const [];
    }
    await log(
      'Sharing the host pacman cache read-only (${await sizeOf(cache)})',
    );
    return ['-virtfs', sharedFolder(cache, 'pkgcache', 'none')];
  }

  Future<void> _phase(
    String what,
    String name,
    Future<void> Function() work,
  ) async {
    final start = nowSeconds();
    await log(what);
    await work();
    await ok('$name: ${nowSeconds() - start}s');
  }

  List<String> get _options => [
    ...['-i', settings.sshKey],
    ...['-o', 'StrictHostKeyChecking=no'],
    ...['-o', 'UserKnownHostsFile=/dev/null', '-o', 'LogLevel=ERROR'],
  ];

  List<String> _copyWords(String script) => [
    ..._options,
    ...['-P', port, '${settings.guestDir}/$script'],
    '$user@127.0.0.1:/tmp/$script',
  ];

  Future<int> _ssh(
    List<String> command, {
    String? connect,
    bool out = true,
    bool err = true,
  }) {
    final wait = connect ?? settings.get('BUILD_SSH_CONNECT_TIMEOUT') ?? '5';
    return show(
      'ssh',
      [
        ..._options,
        ...['-o', 'ConnectTimeout=$wait', '-p', port],
        '$user@127.0.0.1',
        ...command,
      ],
      out: out,
      err: err,
    );
  }

  Future<bool> _waitForSsh() async {
    await log('Waiting for guest ssh (first boot runs cloud-init)');
    final start = nowSeconds();
    while (_isUp && nowSeconds() < start + 300) {
      const probe = ['-o', 'BatchMode=yes', 'true'];
      if (await _ssh(probe, connect: '1', err: false) == 0) {
        await ok('guest reachable after ${nowSeconds() - start}s');
        return true;
      }
      await sleep(1);
    }
    return false;
  }
}

/// Makes the key for the guests. It opens nothing but them.
Future<void> _ensureKey(Settings settings) async {
  final key = settings.sshKey;
  if (File(key).existsSync()) return;
  await log('Generating sandbox SSH key (throwaway, sandbox-only)');
  await must('install', ['-d', '-m', '700', settings.baseDir]);
  await must('ssh-keygen', [
    ...['-t', 'ed25519', '-N', '', '-q'],
    ...['-C', 'vmbox-sandbox-key', '-f', key],
  ]);
  await ok('key: $key');
}

/// Writes the image [to] that tells cloud-init about the user and the key.
Future<void> _buildSeed(Settings settings, String work, String to) async {
  final key = File('${settings.sshKey}.pub').readAsStringSync().trimRight();
  final user = settings.guestUser;
  // sudo asks for no password: nobody would see the question.
  File('$work/user-data').writeAsStringSync('''
#cloud-config
users:
  - name: $user
    groups: [wheel]
    shell: /bin/bash
    sudo: ["ALL=(ALL) NOPASSWD:ALL"]
    lock_passwd: false
    ssh_authorized_keys:
      - $key

# Password login on the serial console, for debugging a guest whose sshd is
# broken. Harmless: the VM is unreachable from outside the host.
chpasswd:
  expire: false
  list: |
    $user:vmbox
    root:vmbox

ssh_pwauth: true
preserve_hostname: false

''');
  File(
    '$work/meta-data',
  ).writeAsStringSync('instance-id: vmbox-golden\nlocal-hostname: vmbox\n');
  await must('xorrisofs', [
    ...['-output', to, '-volid', 'CIDATA', '-joliet', '-rational-rock'],
    ...['-quiet', '$work/user-data', '$work/meta-data'],
  ]);
  if (!File(to).existsSync() || File(to).lengthSync() == 0) {
    await die('seed ISO generation produced an empty file');
  }
}

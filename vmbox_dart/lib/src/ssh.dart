/// The way into a guest by ssh.
///
/// The keys of guests are neither checked nor kept: a reset makes new ones.
library;

import 'dart:io';

import 'package:vmbox/src/box.dart';
import 'package:vmbox/src/tools.dart';

/// ssh to a sandbox.
extension BoxSsh on Box {
  /// The ssh port on this PC.
  Future<String> sshPort() async =>
      get('ssh_port') ?? await die("sandbox '$name' has no ssh port in meta");

  /// The words of an ssh call that runs [command]. Options may come first in
  /// [command]. ssh takes the first value of an option, so [connect], the
  /// seconds to wait for a connection, cannot be changed by a later one.
  Future<List<String>> sshWords(List<String> command, {int? connect}) async {
    final wait = connect ?? settings.get('VMBOX_SSH_CONNECT_TIMEOUT') ?? 5;
    return [
      ...['-i', settings.sshKey],
      for (final option in [
        'StrictHostKeyChecking=no',
        'UserKnownHostsFile=/dev/null',
        'GlobalKnownHostsFile=/dev/null',
        'LogLevel=ERROR',
        'ConnectTimeout=$wait',
        'ServerAliveInterval=5',
      ]) ...['-o', option],
      ...['-p', await sshPort()],
      '${settings.guestUser}@127.0.0.1',
      ...command,
    ];
  }

  /// Runs [command] in the guest. 255 is a lost link, a dead sshd and a clean
  /// poweroff alike, so the verdict never trusts it alone.
  Future<int> ssh(
    List<String> command, {
    bool closed = false,
    bool out = true,
    bool err = true,
  }) async => await show(
    'ssh',
    await sshWords(command),
    closed: closed,
    out: out,
    err: err,
  );

  /// What [command] says in the guest.
  Future<({int code, String text})> sshAsk(
    List<String> command, {
    bool quiet = false,
  }) async => await ask('ssh', await sshWords(command), quiet: quiet);

  /// Copies [from] of this PC to [to] in the guest.
  Future<int> copyIn(String from, String to) async => await show('scp', [
    ...['-i', settings.sshKey],
    ...['-o', 'StrictHostKeyChecking=no'],
    ...['-o', 'UserKnownHostsFile=/dev/null', '-o', 'LogLevel=ERROR'],
    ...['-P', await sshPort(), '-r', from],
    '${settings.guestUser}@127.0.0.1:$to',
  ]);

  /// Gives the blocks that the guest freed back to this PC. Nothing waits for
  /// it, and a failure costs only space.
  Future<void> trim() async {
    const command = 'sudo systemd-run --quiet --collect fstrim /';
    if (await ssh([command], out: false, err: false) != 0) {
      await warn(
        "could not trim the disk of '$name' "
        '-- its overlay keeps deleted blocks',
      );
    }
  }

  /// Waits until the guest answers, [seconds] by the clock at most.
  ///
  /// qemu takes a connection before the guest listens, so a try lasts the
  /// whole connect timeout: one second keeps close to the guest.
  Future<bool> waitForSsh(int seconds) async {
    final start = nowSeconds();
    final words = await sshWords(['-o', 'BatchMode=yes', 'true'], connect: 1);
    for (;;) {
      final now = nowSeconds();
      if (now >= start + seconds) return false;
      if (isRunning && await _answers(words)) return true;
      // A qemu that has ended will never answer.
      if (!isRunning && now - start > 3) return false;
      await sleep(1);
    }
  }

  Future<bool> _answers(List<String> words) async =>
      await show('ssh', words, closed: true, err: false) == 0;

  /// [waitForSsh], and the program ends if there is no answer.
  Future<void> needSsh(int seconds) async {
    if (!await waitForSsh(seconds)) {
      await die("sandbox '$name' did not become reachable");
    }
  }
}

/// Whether there is a socket at [path].
bool isSocket(String path) =>
    FileSystemEntity.typeSync(path) == FileSystemEntityType.unixDomainSock;

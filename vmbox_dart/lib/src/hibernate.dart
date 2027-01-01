/// `vm hibernate-setup`: lets a sandbox hibernate and resume. It changes only
/// the overlay; a new base would break every other sandbox.
library;

import 'package:vmbox/src/box.dart';
import 'package:vmbox/src/launch.dart';
import 'package:vmbox/src/ssh.dart';
import 'package:vmbox/src/tools.dart';

const String _script = '/var/tmp/vmbox-hibernate-setup.sh';
const String _profile = '/var/tmp/vmbox-x11.sh';

/// `vm hibernate-setup`.
Future<void> setUpHibernate(Settings settings, List<String> args) async {
  final box = await Box.existing(settings, args);
  final name = box.name;
  var swap = '0';
  if (args.length > 1 && args[1] == '--swap-mb') {
    swap = args.length > 2 ? args[2] : '';
    if (!RegExp(r'^[0-9]+$').hasMatch(swap)) await die('--swap-mb needs MiB');
  }

  if (!box.isRunning) await box.boot();
  final guest = settings.guestDir;
  if (await box.copyIn('$guest/hibernate-setup.sh', _script) != 0) {
    await die('could not copy the setup script in');
  }
  if (await box.copyIn('$guest/vmbox-x11.sh', _profile) != 0) {
    await die('could not copy vmbox-x11.sh in');
  }
  if (await box.ssh(['sudo bash $_script $swap $_profile'], closed: true) !=
      0) {
    await die('hibernate setup failed in the guest');
  }

  await log("Rebooting '$name' so the new kernel cmdline applies");
  // Not `vm run`: that boots the guest again to read the exit code.
  await box.ssh(
    ['sudo systemctl poweroff'],
    closed: true,
    out: false,
    err: false,
  );
  await waitWhile(() => box.isRunning, 90);
  if (box.isRunning) {
    await die("sandbox '$name' did not power off within 90s");
  }
  await box.boot();

  // no-kvmclock: else a resumed guest does not read its clock.
  const check = 'grep -q "resume_offset=.*no-kvmclock" /proc/cmdline';
  if (await box.ssh([check], closed: true) != 0) {
    await die(
      'the guest booted without resume_offset=/no-kvmclock on its cmdline',
    );
  }
  // By sudo: polkit says no to a session without a seat.
  const manager =
      'org.freedesktop.login1 /org/freedesktop/login1 '
      'org.freedesktop.login1.Manager';
  final can = await box.sshAsk(['sudo busctl call $manager CanHibernate']);
  if (can.code != 0) throw Stop(can.code);
  if (can.text != 's "yes"') {
    final said = can.text.isEmpty ? 'nothing' : can.text;
    await die('logind CanHibernate says: $said');
  }
  await ok("'$name' can hibernate and resume (logind CanHibernate=yes)");
}

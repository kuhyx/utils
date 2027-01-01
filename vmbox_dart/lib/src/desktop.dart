/// The screen of a guest, its desktop, and stand-ins for programs in it.
library;

import 'dart:io';

import 'package:vmbox/src/box.dart';
import 'package:vmbox/src/launch.dart';
import 'package:vmbox/src/qmp.dart';
import 'package:vmbox/src/ssh.dart';
import 'package:vmbox/src/tools.dart';

/// `vm screenshot`: qemu draws the picture, so no viewer is needed.
Future<void> screenshot(Settings settings, List<String> args) async {
  final box = await Box.existing(settings, args);
  final name = box.name;
  final given = args.length > 1 ? args[1] : '';
  final out = given.isEmpty ? '${Directory.current.path}/$name.png' : given;
  if (!box.isRunning) {
    await die("sandbox '$name' is not running (start it with: vm ssh $name)");
  }
  final words = {'filename': File(out).absolute.path, 'format': 'png'};
  if (!await qmpDo(box.control, 'screendump', words: words)) {
    await die('screendump failed');
  }
  final file = File(out);
  if (!file.existsSync() || file.lengthSync() == 0) {
    await die('screendump produced an empty file');
  }
  await ok('screenshot: $out (${await sizeOf(out)})');
  await put(out);
}

/// `vm lightdm`: the desktop starts as on this PC, by lightdm.
Future<void> useLightdm(Settings settings, List<String> args) async {
  final box = await Box.existing(settings, args);
  final name = box.name;
  if (!box.isRunning) await box.boot();

  await log("Switching '$name' to lightdm autologin -> i3 (host topology)");
  for (final file in const ['desktop-lightdm.sh', 'vmbox-x11.sh']) {
    if (await box.copyIn('${settings.guestDir}/$file', '/tmp/$file') != 0) {
      await die("could not copy $file into '$name'");
    }
  }
  const script = '/tmp/desktop-lightdm.sh';
  final command = 'chmod +x $script && sudo $script ${settings.guestUser}';
  if (await box.ssh([command]) != 0) {
    await die("lightdm switch failed in '$name'");
  }

  await log("Rebooting '$name' to bring lightdm up");
  // qemu ends at a reboot, so the start is ours.
  await box.ssh(['sudo systemctl reboot'], out: false, err: false);
  await waitWhile(() => box.isRunning, 60);
  if (box.isRunning) await die("'$name' did not go down for the reboot");
  await box.launch();
  final wait = settings.number('VMBOX_DESKTOP_REBOOT_SSH_TIMEOUT', 150);
  if (!await box.waitForSsh(wait)) {
    await die("'$name' did not come back after the reboot");
  }

  const question =
      'export VMBOX_X_WAIT=45; . /etc/profile.d/vmbox-x11.sh; '
      "printf '%s %s %s' "
      r'"$(systemctl is-active lightdm.service)" '
      r'"$(systemctl is-enabled getty@tty1.service 2>/dev/null || echo -)" '
      r'"${DISPLAY:-none}"';
  final said = await box.sshAsk([question], quiet: true);
  if (said.code != 0) throw Stop(said.code);
  final state = said.text;
  if (!RegExp(r'^active .* :0$', dotAll: true).hasMatch(state)) {
    await die(
      "lightdm did not come up cleanly in '$name' "
      '(lightdm/getty@tty1/DISPLAY: $state)',
    );
  }
  await ok(
    "'$name': lightdm.service active, "
    'autologin i3 session on ${state.split(' ').last}',
  );
}

/// `vm shim`: a program of the guest only notes its calls from now on.
Future<void> shim(Settings settings, List<String> args) async {
  final box = await Box.named(settings, args);
  final name = box.name;
  String word(int place, String other) =>
      args.length > place && args[place].isNotEmpty ? args[place] : other;
  final tool = word(1, '');
  final mode = word(2, 'exit');
  if (tool.isEmpty) {
    await die('usage: vm shim <name> <tool> [exit[:N]|hang|sleep:S]');
  }
  await box.require();
  if (!box.isRunning) await box.boot();

  const script = '/tmp/shim.sh';
  if (await box.copyIn('${settings.guestDir}/shim.sh', script) != 0) {
    await die("could not copy shim.sh into '$name'");
  }
  final command = "chmod +x $script && sudo $script '$tool' '$mode'";
  if (await box.ssh([command]) != 0) {
    await die("shim install failed in '$name'");
  }
  await ok(
    "'$name': $tool is now a shim ($mode); "
    'calls logged to /var/log/vmbox-shim/$tool.log',
  );
}

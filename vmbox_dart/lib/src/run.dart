/// `vm run`: runs a command and says what became of the machine.
///
/// A command may power the guest off, and ssh then ends with 255, as after a
/// crash. So the guest writes the exit code to its disk, which outlives it,
/// and the verdict comes from the files of this PC.
library;

import 'package:vmbox/src/box.dart';
import 'package:vmbox/src/launch.dart';
import 'package:vmbox/src/serial.dart';
import 'package:vmbox/src/ssh.dart';
import 'package:vmbox/src/tools.dart';
import 'package:vmbox/src/verdict.dart';

/// Where the guest keeps the exit code.
const String _codeFile = '/var/tmp/vmbox.rc';

final RegExp _goingDown = RegExp('System Power Off|systemd-shutdown|reboot: ');

/// `vm run`; gives the exit code of this program.
Future<int> runIn(Settings settings, List<String> args) async {
  final name = (await Box.existing(settings, args)).name;
  final words = args.sublist(1);
  final changes = <String, String>{};
  while (words.isNotEmpty && const ['--uefi', '--bios'].contains(words.first)) {
    changes['VMBOX_FIRMWARE'] = words.removeAt(0).substring(2);
  }
  if (words.isEmpty) {
    await die('usage: vm run <name> [--uefi|--bios] <command...>');
  }

  var box = Box(settings.change(changes), name);
  final int number;
  if (box.isRunning) {
    final last = box.nextSerial() - 1;
    number = last < 0 ? 0 : last;
  } else {
    number = await box.boot();
    await box.trim();
    // sshd answers before the autologin has started Xorg, so only a run that
    // boots the guest waits for the desktop.
    final wait =
        settings.get('VMBOX_X_WAIT') ??
        settings.get('VMBOX_X_WAIT_ON_BOOT') ??
        '20';
    box = Box(box.settings.change({'VMBOX_X_WAIT': wait}), name);
  }
  return await _Run(box, box.serial(number)).go(words.join(' '));
}

class _Run {
  _Run(this.box, this.serialLog) : before = box.eventLines.length;

  final Box box;

  /// The serial log of this boot.
  final String serialLog;

  /// How many events are there already: an older boot wrote them.
  final int before;

  Future<int> go(String command) async {
    await log("Running in '${box.name}': $command");
    final code = await _run(command);
    await _settle(code);
    return await _finish(code);
  }

  /// Finds the desktop of the guest: `sh -c` reads no profile. The test for
  /// the file must stay, as `.` on a missing one ends the whole shell.
  String get _setUp =>
      'export VMBOX_X_WAIT=${box.settings.get('VMBOX_X_WAIT') ?? 0}; '
      '[ -f /etc/profile.d/vmbox-x11.sh ] && . /etc/profile.d/vmbox-x11.sh;';

  Future<int> _run(String command) async {
    if (await _sshWorks()) {
      // No stdin: an installer that asks takes its default.
      final line =
          "sh -c '$_setUp { $command; } ; "
          "echo \$? | sudo tee $_codeFile >/dev/null' </dev/null";
      return await box.ssh([line], closed: true);
    }
    if (!isSocket(box.console)) {
      await die("no serial console socket for '${box.name}'");
    }
    return await showOnConsole(
      box,
      '$_setUp { $command ; } ; echo \$? > $_codeFile',
    );
  }

  Future<bool> _sshWorks() async {
    final chosen = box.settings.get('VMBOX_TRANSPORT');
    if (chosen == 'ssh' || chosen == 'serial') return chosen == 'ssh';
    const probe = ['-o', 'BatchMode=yes', '-o', 'ConnectTimeout=4', 'true'];
    return await box.ssh(probe, closed: true, err: false) == 0;
  }

  bool get _isGoingDown => lettersOf(serialLog).contains(_goingDown);

  bool get _isDown => lettersOf(serialLog).contains(poweroffMarker);

  /// Gives a guest that goes down the time to write its last lines.
  ///
  /// Nothing says at once whether it does: the console gives 0 during a
  /// poweroff and the log has the signs seconds later. So every run waits a
  /// short time for a sign, and only a run with a sign waits long.
  Future<void> _settle(int code) async {
    bool isQuiet() => box.isRunning && code != 255 && !_isGoingDown;
    await waitWhile(isQuiet, box.settings.number('VMBOX_SETTLE_GRACE', 3));
    if (isQuiet()) return;
    final poweroff = box.settings.number('VMBOX_SETTLE_POWEROFF', 30);
    await waitWhile(() => box.isRunning && !_isDown, poweroff);
    await waitWhile(() => box.isRunning && _isDown, 15);
  }

  Future<int> _finish(int code) async {
    await say('');
    final verdict = await box.verdict(serialLog, before);
    // A new boot would use up the image that the caller wants to test.
    if (verdict == 8) return verdict;
    if (!box.isRunning) {
      final kept = await _keptCode();
      if (kept.isEmpty) {
        await log(
          'no exit code recorded '
          '(the command never returned before the machine stopped)',
        );
        return verdict;
      }
      await log('command exit code (recovered from the stopped guest): $kept');
      return int.parse(kept);
    }
    if (code == 255) {
      await warn(
        'ssh reported 255 but the guest is still running '
        '-- connection issue, not a shutdown',
      );
    }
    return code;
  }

  /// Boots the sandbox again to read the exit code on its disk.
  ///
  /// The verdict is out already, so each wait is short: a sandbox that does
  /// not boot any more is a normal result of a test.
  Future<String> _keptCode() async {
    final settings = box.settings;
    const command = 'cat $_codeFile 2>/dev/null';
    try {
      await hushed(box.launch, errors: true);
      final wait = settings.number('VMBOX_RECOVER_SSH_TIMEOUT', 60);
      if (await box.waitForSsh(wait)) {
        final said = await box.sshAsk([command], quiet: true);
        return said.text.replaceAll(RegExp('[^0-9]'), '');
      }
    } on Stop {
      return '';
    }
    final text = await onConsole(
      box,
      command,
      seconds: settings.number('VMBOX_RECOVER_SERIAL_TIMEOUT', 30),
    );
    final number = RegExp('^[0-9]+', multiLine: true).firstMatch(text ?? '');
    return number?[0] ?? '';
  }
}

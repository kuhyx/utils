/// `vm wake`: a guest powers off or hibernates, and its clock wakes it.
///
/// qemu does not wake a guest from S4 or S5 when the CMOS alarm fires, so this
/// does it: qemu pauses when the guest goes down, which keeps the CMOS; the
/// alarm comes from there; at that time the machine starts again with its
/// clock at the alarm.
library;

import 'package:vmbox/src/alarm.dart';
import 'package:vmbox/src/box.dart';
import 'package:vmbox/src/launch.dart';
import 'package:vmbox/src/qmp.dart';
import 'package:vmbox/src/ssh.dart';
import 'package:vmbox/src/tools.dart';
import 'package:vmbox/src/verdict.dart';

// The exit codes, one for each way to fail.
const int _notArmed = 9;
const int _neverDown = 10;
const int _notBack = 11;
const int _tooLong = 12;
const int _wrongStop = 13;
const int _wrongClock = 14;

Future<void> _tell(String key, Object? value) => say('RTCWAKE $key=$value');

String _utc(int seconds) => DateTime.fromMillisecondsSinceEpoch(
  seconds * 1000,
  isUtc: true,
).toIso8601String().substring(0, 19);

/// `vm wake`; gives the exit code of this program.
Future<int> wake(Settings settings, List<String> args) async {
  final box = await Box.existing(settings, args);
  final words = args.sublist(1);
  var speed = '1';
  var longest = '900';
  String next() => words.isEmpty ? '' : words.removeAt(0);
  while (words.isNotEmpty) {
    if (words.first == '--accel') {
      next();
      speed = next();
    } else if (words.first == '--max-wait') {
      next();
      longest = next();
    } else {
      if (words.first == '--') next();
      break;
    }
  }
  if (!RegExp(r'^[1-9][0-9]*$').hasMatch(speed)) {
    await die('--accel needs a positive integer');
  }
  if (!RegExp(r'^[0-9]+$').hasMatch(longest)) {
    await die('--max-wait needs seconds');
  }
  if (words.isEmpty) {
    await die(
      'usage: vm wake <name> [--accel N] [--max-wait S] '
      '[--] <guest command...>',
    );
  }
  if (!box.isRunning) await box.boot();
  return await _Wake(
    box,
    int.parse(speed),
    int.parse(longest),
  ).go(words.join(' '));
}

class _Wake {
  _Wake(this.box, this.speed, this.longest) : hardware = _Hardware(box.command);

  final Box box;
  final int speed;
  final int longest;
  final _Hardware hardware;

  Future<int> go(String command) async {
    final name = box.name;
    const pause = {'shutdown': 'pause'};
    if (!await qmpDo(box.control, 'set-action', words: pause)) {
      await die('could not set shutdown=pause over QMP');
    }
    final before = box.eventLines.length;
    await log(
      "Running in '$name' "
      '(machine will pause, not exit, when it goes down): $command',
    );
    final ssh = await open('ssh', await box.sshWords([command]), closed: true);
    final isDown = await _waitForStop(before);
    ssh.kill();
    if (!isDown) {
      await warn('the guest did not go down within ${_downTime}s');
      await _tell('result', 'never-down');
      return _neverDown;
    }
    await ssh.exitCode;

    final kind = box.stopAfter(before);
    if (kind != 'guest-shutdown' && kind != 'hibernate') {
      await warn("the guest stopped by '$kind', not a poweroff or hibernate");
      // Paused it would look as if it ran.
      await _quit();
      await _tell('result', 'wrong-stop:$kind');
      return _wrongStop;
    }
    await _tell('down', kind == 'hibernate' ? kind : 'poweroff');
    return await _sleepAndWake();
  }

  int get _downTime => box.settings.number('VMBOX_WAKE_DOWN_TIMEOUT', 240);

  int get _upTime => box.settings.number('VMBOX_WAKE_UP_TIMEOUT', 180);

  static final RegExp _stop = RegExp('"event": "(SHUTDOWN|GUEST_PANICKED)"');

  /// Waits for a stop in the events after the first [before].
  Future<bool> _waitForStop(int before) async {
    final end = nowSeconds() + _downTime;
    while (nowSeconds() < end) {
      if (box.eventLines.skip(before).any(_stop.hasMatch)) return true;
      if (!box.isRunning) return false;
      await sleep(1);
    }
    return false;
  }

  Future<void> _quit() async {
    final pid = box.qemuPid;
    await qmpDo(box.control, 'quit', quiet: true);
    await waitWhile(() => isAlive(pid), 30);
    if (box.isRunning) {
      await die("qemu for '${box.name}' did not exit after quit");
    }
  }

  Future<T> _ask<T>(Future<T> Function(Qmp) question) async {
    final qmp = await Qmp.open(box.control);
    try {
      return await question(qmp);
    } finally {
      qmp.close();
    }
  }

  Future<Alarm> _alarm() async {
    final base = box.settings.number('VMBOX_PM_BASE', 0x600);
    try {
      return await _ask((qmp) => readAlarm(qmp, base));
    } on QmpError catch (error) {
      await complain('$error');
      return await die('could not read the CMOS alarm over QMP');
    }
  }

  Future<int> _sleepAndWake() async {
    final alarm = await _alarm();
    final regs = alarm.regs.entries.map((entry) {
      final hex = entry.value.toRadixString(16).padLeft(2, '0');
      return '"${entry.key}":"0x$hex"';
    });
    await _tell('rtc_at_down', _utc(alarm.now));
    await _tell('cmos_regs', '{${regs.join(',')}}');
    await _tell('aie', alarm.isOn);
    await _tell('rtc_en', alarm.canWake);
    final at = alarm.at;
    if (!alarm.isArmed || at == null) {
      await warn(
        'NO WAKE ARMED: alarm interrupt disabled in CMOS '
        '-- the machine would stay off',
      );
      await _quit();
      await _tell('result', 'not-armed');
      return _notArmed;
    }
    final lead = at - alarm.now;
    await _tell('armed_epoch', at);
    await _tell('armed_utc', _utc(at));
    await _tell('lead_guest_s', lead);
    if (alarm.canWake == false) {
      await warn(
        'PM1_EN.RTC_EN is clear: QEMU does not care, '
        'but a real chipset may not wake',
      );
    }

    final wait = (lead + speed - 1) ~/ speed;
    if (wait > longest) {
      await warn(
        'alarm is ${lead}s of guest time away (${wait}s real at x$speed) '
        '> --max-wait $longest',
      );
      await _quit();
      await _tell('result', 'too-far');
      return _tooLong;
    }
    await log(
      'Machine is off; alarm in ${lead}s guest time '
      '-> waiting ${wait}s real (x$speed)',
    );
    final start = nowSeconds();
    await sleep(wait);
    await _tell('accel', speed);
    await _tell('waited_real_s', nowSeconds() - start);

    // A faster wait ends before the alarm, and a PC wakes at the alarm.
    final now = await _ask(guestClock);
    final base = now > at ? now : at;
    await _tell('poweron_rtc', _utc(base));
    await _quit();
    return await _powerOn(base, at);
  }

  Future<int> _powerOn(int base, int alarm) async {
    final name = box.name;
    await log(
      "Powering '$name' on (RTC ${_utc(base)}, "
      '${hardware.memory}M x${hardware.cores}, ${hardware.firmware})',
    );
    final start = nowSeconds();
    final again = box.settings.change({
      'VMBOX_MEM': hardware.memory,
      'VMBOX_SMP': hardware.cores,
      'VMBOX_FIRMWARE': hardware.firmware,
      'VMBOX_RTC_ONCE': _utc(base),
      'VMBOX_START_TIMEOUT': '$_upTime',
      // After a resume qemu's own watchdog waits 2.4 s and the driver of the
      // guest sends a sign each 15 s, so it would reset every guest.
      'VMBOX_WATCHDOG_ACTION': 'none',
    });
    try {
      await hushed(Box(again, name).start);
    } on Stop {
      await warn('the guest did not come back within ${_upTime}s');
      await _tell('result', 'not-back');
      return _notBack;
    }
    final back = nowSeconds();
    final said = await box.sshAsk(['date +%s']);
    if (said.code != 0) throw Stop(said.code);
    final guest = int.tryParse(said.text.replaceAll(RegExp('[^0-9]'), ''));
    if (guest == null) await die('the guest did not say its time');
    await _tell('back_after_real_s', back - start);
    await _tell('guest_clock_at_ssh', _utc(guest));
    await _tell('up_after_alarm_guest_s', guest - alarm);
    if (guest < alarm) {
      await warn(
        'guest clock is ${alarm - guest}s BEHIND its own alarm: '
        'it did not read',
      );
      await warn(
        'the RTC (kvmclock?). Run: vm hibernate-setup $name  '
        '(adds no-kvmclock)',
      );
      await _tell('result', 'clock-not-from-rtc');
      return _wrongClock;
    }
    await _tell('result', 'woke');
    await ok(
      'WAKE: guest is back ${guest - alarm}s (guest clock) after its alarm',
    );
    return 0;
  }
}

/// What the running qemu has. A guest resumes only on the hardware it
/// hibernated on, so the next start takes this and not today's settings.
class _Hardware {
  _Hardware(List<String> words)
    : memory = _after(words, '-m'),
      cores = _after(words, '-smp'),
      firmware = words.any((word) => word.startsWith('if=pflash'))
          ? 'uefi'
          : 'bios';

  final String memory;
  final String cores;
  final String firmware;

  static String _after(List<String> words, String option) {
    final place = words.lastIndexOf(option) + 1;
    return place > 0 && place < words.length ? words[place] : '';
  }
}

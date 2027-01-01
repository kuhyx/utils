/// The alarm in the CMOS clock of a guest that is down, read over QMP.
///
/// qemu keeps the CMOS of a guest that went down while it is paused, so this
/// is what the guest armed and not what it says about itself. The registers
/// hold only hour, minute and second: it fires at the next time they match.
library;

import 'package:vmbox/src/qmp.dart';

const int _day = 24 * 3600;

/// The alarm of a guest.
class Alarm {
  /// The alarm in the registers [regs] of a clock at [now], in seconds since
  /// 1970. [power] is the register PM1_EN, if it was read.
  Alarm(this.now, this.regs, int? power)
    : isOn = regs['reg_b']! & 0x20 != 0,
      canWake = power == null ? null : power & 0x400 != 0,
      at = _nextMatch(now, regs);

  /// The clock of the guest.
  final int now;

  /// The registers `sec`, `min`, `hour` and `reg_b`.
  final Map<String, int> regs;

  /// Whether the alarm interrupt is on (AIE).
  final bool isOn;

  /// Whether the clock may wake the machine (PM1_EN.RTC_EN).
  final bool? canWake;

  /// When it fires, in seconds since 1970; null if it never does.
  final int? at;

  /// Whether a real PC would wake up.
  bool get isArmed => isOn && at != null;
}

int? _nextMatch(int now, Map<String, int> regs) {
  final regB = regs['reg_b']!;
  final isBcd = regB & 0x04 == 0;
  final second = _field(regs['sec']!, isBcd);
  final minute = _field(regs['min']!, isBcd);
  final hour = _hour(regs['hour']!, isBcd, regB & 0x02 != 0);
  for (var time = now; time <= now + _day; time++) {
    final rest = time % _day;
    if ((second == null || rest % 60 == second) &&
        (minute == null || rest ~/ 60 % 60 == minute) &&
        (hour == null || rest ~/ 3600 == hour)) {
      return time;
    }
  }
  return null;
}

/// The number in an alarm register; null when any value matches.
int? _field(int raw, bool isBcd) {
  if (raw & 0xC0 == 0xC0) return null;
  return isBcd ? (raw >> 4) * 10 + (raw & 0x0F) : raw;
}

int? _hour(int raw, bool isBcd, bool is24) {
  if (raw & 0xC0 == 0xC0) return null;
  if (is24) return _field(raw, isBcd);
  final hour = _field(raw & 0x7F, isBcd);
  // Bit 7 is the afternoon.
  return hour == null ? null : hour % 12 + (raw & 0x80 != 0 ? 12 : 0);
}

/// The clock of the guest in seconds since 1970, read as UTC.
Future<int> guestClock(Qmp qmp) async {
  final answer = await qmp.call('qom-get', {
    'path': '/machine',
    'property': 'rtc-time',
  });
  if (answer case {
    'tm_year': final int year,
    'tm_mon': final int month,
    'tm_mday': final int day,
    'tm_hour': final int hour,
    'tm_min': final int minute,
    'tm_sec': final int second,
  }) {
    final time = DateTime.utc(
      year + 1900,
      month + 1,
      day,
      hour,
      minute,
      second,
    );
    return time.millisecondsSinceEpoch ~/ 1000;
  }
  throw QmpError('unreadable rtc-time: $answer');
}

/// Reads the alarm of the guest, which must be stopped. [base] is the port of
/// the power registers.
Future<Alarm> readAlarm(Qmp qmp, int base) async {
  if (await qmp.call('query-status') case {'running': true}) {
    // The guest uses the same index register.
    throw const QmpError('guest is running; read only after it stopped');
  }
  final regs = <String, int>{};
  // Never 0x0C: a read of it clears the alarm flag.
  for (final (name, index) in const [
    ('sec', 0x01),
    ('min', 0x03),
    ('hour', 0x05),
    ('reg_b', 0x0B),
  ]) {
    final hex = index.toRadixString(16).padLeft(2, '0');
    await _monitor(qmp, 'o /b 0x70 0x$hex');
    regs[name] = await _portIn(qmp, 'b', 0x71);
  }
  final power = await _portIn(qmp, 'h', base + 2);
  return Alarm(await guestClock(qmp), regs, power);
}

Future<String> _monitor(Qmp qmp, String line) async =>
    '${await qmp.call('human-monitor-command', {'command-line': line})}';

final RegExp _value = RegExp(r'=\s*0x([0-9a-fA-F]+)');

Future<int> _portIn(Qmp qmp, String size, int port) async {
  final hex = port.toRadixString(16);
  final match = _value.firstMatch(await _monitor(qmp, 'i /$size 0x$hex'));
  if (match == null) throw QmpError('unreadable I/O port 0x$hex');
  return int.parse(match[1]!, radix: 16);
}

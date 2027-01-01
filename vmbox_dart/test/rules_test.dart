/// The rules of `vm` one by one, in a folder of its own: no qemu, no guest.
library;

import 'dart:io';

import 'package:test/test.dart';
import 'package:vmbox/src/alarm.dart';
import 'package:vmbox/src/box.dart';
import 'package:vmbox/src/firmware.dart';
import 'package:vmbox/src/launch.dart';
import 'package:vmbox/src/profile.dart';
import 'package:vmbox/src/serial.dart';
import 'package:vmbox/src/tools.dart';
import 'package:vmbox/src/verdict.dart';

// 2026-10-01T09:01:53Z, the clock of a real guest.
const int _now = 1790845313;

Alarm _alarm(int sec, int min, int hour, int regB, {int now = _now, int? en}) =>
    Alarm(now, {'sec': sec, 'min': min, 'hour': hour, 'reg_b': regB}, en);

String? _time(Alarm alarm) => switch (alarm.at) {
  null => null,
  final at => DateTime.fromMillisecondsSinceEpoch(
    at * 1000,
    isUtc: true,
  ).toIso8601String().substring(0, 19),
};

String _shutdown(String reason, {bool guest = true}) =>
    '{"event":"SHUTDOWN","data":{"guest":$guest,"reason":"$reason"}}';

const String _toDisk = '{"event":"SUSPEND_DISK"}';

void main() {
  late Directory home;
  late Settings settings;

  setUp(() {
    home = Directory.systemTemp.createTempSync('vmbox.');
    settings = Settings({
      'VMBOX_HOME': home.path,
      'PATH': Platform.environment['PATH']!,
      'VMBOX_PROFILES_DIR': '${home.path}/profiles',
    });
    Directory('${home.path}/profiles').createSync();
    File('${home.path}/profiles/lap.conf').writeAsStringSync(
      '# a note\nsmp=4,sockets=1,cores=2,threads=2\nmem_mb=7936\n'
      'disk_bps=1000\ndisk_iops=50\ncpu_quota=100%\ncpu_period=10ms\nempty=\n',
    );
    File('${home.path}/profiles/small.conf').writeAsStringSync('mem_mb=2048\n');
  });
  tearDown(() => home.deleteSync(recursive: true));

  Box box([String name = 'v', Map<String, String> env = const {}]) {
    final box = Box(settings.change(env), name);
    Directory(box.dir).createSync(recursive: true);
    return box;
  }

  Future<void> isRefused(Future<Object?> Function() body) => expectLater(
    hushed(body, errors: true),
    throwsA(isA<Stop>().having((stop) => stop.code, 'code', 1)),
  );

  group('the alarm', () {
    test('of a real guest is the time that rtcwake printed', () {
      final alarm = _alarm(0x33, 0x02, 0x09, 0x22, en: 0x0520);
      expect(alarm.at, 1790845353);
      expect([alarm.isArmed, alarm.canWake], [true, true]);
    });

    test('is not armed while its interrupt is off', () {
      final alarm = _alarm(0x33, 0x02, 0x09, 0x02);
      expect([alarm.isArmed, alarm.isOn, alarm.canWake], [false, false, null]);
    });

    test('in binary mode', () {
      expect(_time(_alarm(51, 2, 9, 0x26)), '2026-10-01T09:02:51');
    });

    test('of a 12 hour clock', () {
      expect(_time(_alarm(0, 0, 0x89, 0x20)), '2026-10-01T21:00:00');
      expect(_time(_alarm(0, 0, 0x12, 0x20)), '2026-10-02T00:00:00');
      expect(_time(_alarm(0, 0, 0x92, 0x20)), '2026-10-01T12:00:00');
    });

    test('goes on to the next day', () {
      final late = _alarm(0x10, 0, 0, 0x22, now: 1790899190);
      expect(late.at! - late.now, 20);
      expect(_time(_alarm(0, 0, 0x09, 0x22)), '2026-10-02T09:00:00');
    });

    test('with bytes that match any value', () {
      expect(_alarm(0xff, 0xff, 0xff, 0x22).at, _now);
    });

    test('that can never fire is not armed', () {
      final alarm = _alarm(0x75, 0x02, 0x09, 0x22);
      expect([alarm.at, alarm.isArmed], [null, false]);
    });
  });

  group('the last stop', () {
    for (final (name, lines, stop) in [
      ('no event', <String>[], 'none'),
      ('a poweroff', [_shutdown('guest-shutdown')], 'guest-shutdown'),
      ('a reset', [_shutdown('guest-reset')], 'guest-reset'),
      ('a panic', ['{"event":"GUEST_PANICKED"}'], 'panic'),
      ('a newer stop', [_shutdown('guest-reset'), _shutdown('x')], 'x'),
      ('a bad line', ['{"event', _shutdown('x'), 'so'], 'x'),
      ('a button, which proves nothing', ['{"event":"POWERDOWN"}'], 'none'),
      ('the host', ['{"event":"SHUTDOWN","data":{"guest":false}}'], 'host'),
      ('a hibernation', [_toDisk, _shutdown('guest-shutdown')], 'hibernate'),
      (
        'a poweroff after a hibernation',
        [_toDisk, _shutdown('guest-shutdown'), _shutdown('guest-shutdown')],
        'guest-shutdown',
      ),
    ]) {
      test(name, () => expect(lastStop(lines), stop));
    }
  });

  group('the verdict', () {
    const ended = 'Linux\n\x1b[1m[ 9.1] reboot: Power down\x1b[0m\n';
    for (final (name, event, log, code) in [
      ('a clean poweroff', _shutdown('guest-shutdown'), ended, 0),
      ('a poweroff without its last line', _shutdown('guest-shutdown'), '', 3),
      ('a reboot', _shutdown('guest-reset'), ended, 4),
      ('a panic', '{"event":"GUEST_PANICKED"}', ended, 5),
      ('no event and no qemu', '', ended, 6),
      ('a stop by the host', _shutdown('host-signal', guest: false), ended, 6),
      ('a reason nobody knows', _shutdown('odd'), ended, 6),
      ('a hibernation', '$_toDisk\n${_shutdown('guest-shutdown')}', '', 8),
    ]) {
      test(name, () async {
        final one = box();
        File(one.events).writeAsStringSync('$event\n');
        File(one.serial(0)).writeAsStringSync(log);
        final got = await hushed(
          () => one.verdict(one.serial(0), 0),
          errors: true,
        );
        expect(got, code);
      });
    }

    test('a serial log that is not there is dirty', () async {
      final one = box();
      File(one.events).writeAsStringSync(_shutdown('guest-shutdown'));
      final got = await hushed(() => one.verdict('/nope', 0), errors: true);
      expect(got, 3);
    });
  });

  group('the console', () {
    test('without what only a terminal reads', () {
      expect(
        cleanConsole('\x1b[0;1mhi\x1b]3008;start=1\x07 you\r\n'.codeUnits),
        'hi you\n',
      );
    });

    test('the answer stands between the last markers', () {
      expect(
        consoleAnswer('echo S; ls; echo E\nS\n a\nb\nRC=0\nE\n\$ ', 'S', 'E'),
        'a\nb\nRC=0',
      );
    });
  });

  group('a sandbox', () {
    test('has a name that is safe as a folder and as an option', () {
      for (final name in ['demo', 't1_test-2', 'a' * 32]) {
        expect(isPlainName(name), isTrue, reason: name);
      }
      for (final name in [
        ...['', '../escape', 'a/b', '-rf', 'a;rm -rf /', r'a$(id)', 'a\n'],
        'a' * 33,
      ]) {
        expect(isPlainName(name), isFalse, reason: name);
      }
    });

    test('keeps notes', () async {
      final one = box();
      expect(one.get('index'), isNull);
      await one.set('index', '1');
      await one.set('opts', 'a=b=c');
      await one.set('index', '2');
      expect(one.get('index'), '2');
      expect(one.get('opts'), 'a=b=c');
      expect(one.get('ind'), isNull);
      expect(File(one.meta).readAsStringSync(), 'opts=a=b=c\nindex=2\n');
    });

    test('takes no note of two lines: it would forge a key', () async {
      await isRefused(() => box().set('rtc', 'a\nindex=99'));
    });

    test('never uses the number of a serial log again', () {
      final one = box();
      expect(one.nextSerial(), 0);
      File(one.serial(0)).createSync();
      File('${one.serial(0)}.qemu-stderr').createSync();
      File('${one.dir}/serial.old.log').createSync();
      expect(one.nextSerial(), 1);
      File(one.serial(7)).createSync();
      expect(one.nextSerial(), 8);
    });

    test('has all its files in the folder of vmbox', () {
      final one = box();
      for (final path in [
        ...[one.dir, one.overlay, one.meta, one.qmp, one.control, one.console],
        ...[one.events, one.pidFile, one.efiVars, one.serial(0)],
      ]) {
        expect(path, startsWith('${home.path}/vms/v'));
      }
    });

    test('that is not there is refused', () async {
      await isRefused(Box(settings, 'nope').require);
      await box().require();
    });
  });

  group('a profile', () {
    test('of the Yoga: 2 cores with 2 threads, not the CPU of the host', () {
      final shipped = '${Directory.current.parent.path}/vmbox/profiles';
      final yoga = '$shipped/yoga11e.conf';
      expect(valueIn(yoga, 'smp'), '4,sockets=1,cores=2,threads=2');
      expect(valueIn(yoga, 'cpu'), isNot('host'));
      expect(valueIn(yoga, 'disk_gb'), '238');
    });

    test('gives a value, or nothing', () async {
      final one = box();
      expect(one.profiled('mem_mb'), isNull);
      await one.set('profile', 'lap');
      expect(one.profiled('mem_mb'), '7936');
      expect(one.profiled('smp'), '4,sockets=1,cores=2,threads=2');
      expect([one.profiled('nosuch'), one.profiled('empty')], [null, null]);
    });

    test('with a name that is not there, or a path, is refused', () async {
      await checkProfile(settings, 'lap');
      await isRefused(() => checkProfile(settings, 'nosuch'));
      await isRefused(() => checkProfile(settings, '../lap'));
    });

    test('slows the disk down only when it says so', () async {
      final one = box();
      expect(one.driveWord, endsWith(',discard=unmap,detect-zeroes=unmap'));
      await one.set('profile', 'small');
      expect(one.driveLimits, isEmpty);
      await one.set('profile', 'lap');
      expect(
        one.driveWord,
        endsWith(
          ',detect-zeroes=unmap,'
          'throttling.bps-total=1000,throttling.iops-total=50',
        ),
      );
    });

    test('gives qemu a CPU budget only when it says so', () async {
      final one = box();
      await one.set('profile', 'small');
      expect(await one.cpuWrap(), isEmpty);
      await one.set('profile', 'lap');
      expect(
        (await one.cpuWrap()).join(' '),
        'systemd-run --user --scope --quiet --collect '
        '-p CPUQuota=100% -p CPUQuotaPeriodSec=10ms --',
      );
    });
  });

  group('the firmware', () {
    test('is bios, then what the notes say, then the environment', () async {
      expect(await box().firmware(), 'bios');
      expect(await box().firmwareWords(), isEmpty);
      await box().set('firmware', 'uefi');
      expect(await box().firmware(), 'uefi');
      expect(await box('v', {'VMBOX_FIRMWARE': 'bios'}).firmware(), 'bios');
      await isRefused(box('v', {'VMBOX_FIRMWARE': 'coreboot'}).firmware);
    });

    test('uefi: code to read only, and a memory of its own', () async {
      File('${home.path}/CODE.fd').writeAsStringSync('code');
      File('${home.path}/VARS.fd').writeAsStringSync('template');
      final one = box('v', {
        'VMBOX_FIRMWARE': 'uefi',
        'VMBOX_OVMF_CODE': '${home.path}/CODE.fd',
        'VMBOX_OVMF_VARS': '${home.path}/VARS.fd',
      });
      final words = await one.firmwareWords();
      expect(words, hasLength(4));
      expect(words[1], contains('unit=0,readonly=on,file=${home.path}/CODE'));
      expect(words[3], endsWith('unit=1,file=${one.efiVars}'));
      expect(File(one.efiVars).readAsStringSync(), 'template');
    });

    test('uefi without its files does not fall back to bios', () async {
      await isRefused(
        box('v', {
          'VMBOX_FIRMWARE': 'uefi',
          'VMBOX_OVMF_CODE': '${home.path}/nope.fd',
        }).firmwareWords,
      );
    });
  });
}

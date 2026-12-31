@TestOn('linux')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:gatelock/gatelock.dart';
import 'package:test/test.dart';

import 'fake_screen.dart';
import 'twin.dart';

void _put(String path, String text) => File(path)
  ..parent.createSync(recursive: true)
  ..writeAsStringSync(text);

/// What a watch of the X server says after a stall.
class _Server implements ServerWatcher {
  Duration held = Duration.zero;
  int beats = 0;
  bool stopped = false;

  @override
  void beat() => beats++;

  @override
  Future<Duration> stuckSince() async => held;

  @override
  void stop() => stopped = true;

  @override
  Object? noSuchMethod(Invocation call) => super.noSuchMethod(call);
}

/// A watch whose beats, clock and services the test moves by hand.
class _Beats {
  new({String home = ''}) {
    for (final group in ['lock', 'x']) {
      stood(group: group);
    }
    watch = StallWatch(
      _reporter('$_home/spool', log),
      pc: PcStall(['$_home/lock', '$_home/x', '$_home/none']),
      home: home,
      server: server,
      vt: () => vt,
      uptime: () => _now,
      load: () => 'busy',
      repeat: (pause, body) {
        expect(pause, kStallBeat);
        _beat = body;
        return timer;
      },
    );
  }

  final String _home = tempFolder().path;
  final log = <String>[];
  final server = _Server();
  final timer = FakeTimer();
  String vt = 'tty7';
  late final StallWatch watch;
  final Map<String, int> _totals = {};
  Duration _now = Duration.zero;
  late void Function(Timer timer) _beat;

  /// The PC holds [group] still for these milliseconds more.
  void stood({String group = 'lock', int cpu = 0, int memory = 0, int io = 0}) {
    final more = {'cpu': cpu, 'memory': memory, 'io': io};
    for (final MapEntry(key: name, value: ms) in more.entries) {
      final path = '$_home/$group/$name.pressure';
      final total = _totals[path] = (_totals[path] ?? 0) + ms * 1000;
      _put(
        path,
        'some avg10=0.00 total=99999999\nfull avg10=0.00 total=$total\n',
      );
    }
  }

  /// The next beat comes [ms] milliseconds after the last one.
  Future<void> after(int ms) async {
    _now += Duration(milliseconds: ms);
    _beat(timer);
    await pumpEventQueue();
  }

  List<Map<String, Object?>> get reports => _reports('$_home/spool');
}

ErrorReporter _reporter(String spool, List<String> log) =>
    ErrorReporter(app: 'lock', repo: 'r', spool: spool, warn: log.add);

List<Map<String, Object?>> _reports(String spool) {
  final file = File('$spool/lock.jsonl');
  if (!file.existsSync()) return const [];
  return [
    for (final line in file.readAsLinesSync())
      jsonDecode(line) as Map<String, Object?>,
  ];
}

void main() {
  test(
    'a late beat is logged with the load of the PC, others are not',
    () async {
      final beats = _Beats();
      await beats.after(590);
      expect(beats.log, isEmpty);
      expect(beats.server.beats, 1);
      await beats.after(900);
      expect(beats.log, [
        'the lock stood still for 800 ms, 0 ms of it the PC did: busy',
      ]);
      await beats.after(100);
      expect(beats.log, hasLength(1));
      expect(beats.reports, isEmpty);
      beats.watch.stop();
      expect((beats.timer.isActive, beats.server.stopped), (false, true));
    },
  );

  test('a stall of the lock itself over a second is a slow wait', () async {
    final beats = _Beats()..stood(cpu: 100, io: 200);
    await beats.after(2500);
    expect(beats.reports, [
      allOf(
        containsPair('kind', slowKind),
        containsPair('operation', 'lock.frame'),
        containsPair('durationMs', 2400),
        containsPair('pcStalledMs', 300),
        containsPair('still', false),
      ),
    ]);
  });

  test('the PC did it: the services of the lock and of X, summed', () async {
    // A page from swap is memory and disk, and counts once.
    final beats = _Beats()
      ..stood(memory: 800, io: 700)
      ..stood(group: 'x', cpu: 700);
    await beats.after(2500);
    final report = beats.reports.single;
    expect(report['kind'], overloadKind);
    expect(
      report['error'],
      'the lock stood still for 2400 ms, 1500 ms of it the PC stood still',
    );
  });

  test('the X server did it', () async {
    final beats = _Beats()..server.held = const Duration(seconds: 8);
    await beats.after(10100);
    expect(beats.reports.single['kind'], overloadKind);
    expect(
      beats.reports.single['error'],
      'the lock stood still for 10000 ms, 8000 ms of it the X server was '
      'stuck and answered nobody',
    );
    beats.server.held = const Duration(milliseconds: 7900);
    await beats.after(10100);
    expect(beats.reports.last['kind'], slowKind);
  });

  test('nobody waits for a window that is off the monitor', () async {
    final away = _Beats()..vt = 'tty1';
    await away.after(5000);
    final back = _Beats(home: 'tty7')..vt = 'tty1';
    await back.after(100);
    back.vt = 'tty7';
    await back.after(5000);
    for (final beats in [away, back]) {
      expect(beats.reports, isEmpty);
      expect(beats.log.last, contains('was off the monitor'));
    }
    // Without a terminal of its own it is on the one that was shown before.
    await away.after(5000);
    expect(away.reports, hasLength(1));
    await back.after(5000);
    expect(back.reports, hasLength(1));
  });

  test('a real blocked thread is a report', () async {
    final spool = tempFolder().path;
    final watch = await StallWatch.start(
      _reporter(spool, []),
      environment: const {},
    );
    addTearDown(watch.stop);
    sleep(const Duration(milliseconds: 1400));
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(_reports(spool), isNotEmpty);
  });

  test('only a service of its own says how long the PC held it', () {
    final home = tempFolder().path;
    expect(serviceGroup('$home/gone'), isNull);
    _put('$home/cgroup', '0::/user.slice/tmux.scope\n');
    expect(serviceGroup(home), isNull);
    _put('$home/cgroup', '0::/user.slice/lock.service\n');
    expect(serviceGroup(home, '/groups'), '/groups/user.slice/lock.service');
  });

  test('the load names what it could not read', () {
    final proc = tempFolder().path;
    _put('$proc/pressure/cpu', 'some avg10=1.00\nfull avg10=0.00\n');
    _put('$proc/loadavg', '1.0 2.0 3.0\n');
    final load = systemLoad(proc);
    expect(load, startsWith('pressure/cpu: some avg10=1.00 | full avg10=0.00'));
    expect(load, contains('pressure/io: unknown ('));
    expect(load, endsWith('loadavg: 1.0 2.0 3.0'));
    expect(systemLoad(), contains('loadavg: '));
  });

  test('the terminal on the monitor', () {
    final path = '${tempFolder().path}/active';
    expect(activeVt(path), '');
    _put(path, 'tty7\n');
    expect(activeVt(path), 'tty7');
  });
}

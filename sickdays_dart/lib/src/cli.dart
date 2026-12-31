import 'dart:io';

import 'package:args/args.dart';
import 'package:freedays/day_pool.dart';
import 'package:python_compat/python_compat.dart';
import 'package:sickdays/src/api.dart';
import 'package:sickdays/src/errors.dart';
import 'package:sickdays/src/locker.dart';

/// Runs the command `sickdays` and returns its exit code.
///
/// 0 is success or "yes", 1 a refusal or "no", 2 input that makes no sense.
/// [openWindow] shows the picker, which is a Flutter program of its own.
Future<int> runCli(
  List<String> arguments,
  SickDays days, {
  required StringSink out,
  required StringSink err,
  Future<int> Function() openWindow = _openPicker,
}) {
  final lockers = [for (final locker in Locker.values) locker.name];
  final names = lockers.join(', ');
  return runPoolCommand(
    arguments,
    program: 'sickdays',
    description:
        'One shared pool of sick days every gate respects. No cap, no '
        'reason; today or later only.',
    isRefusal: (error) => error is SickDayException,
    out: out,
    err: err,
    commands: {
      'add': PoolCommand(
        help: 'mark a day sick (today or later)',
        usage: '[day]',
        days: (0, 1),
        parser: ArgParser()
          ..addMultiOption(
            'keep',
            allowed: lockers,
            splitCommas: false,
            valueHelp: 'LOCKER',
            help: 'keep this locker active (repeatable; one of $names)',
          ),
        run: (found) => _add(days, found, out),
      ),
      'keep': PoolCommand(
        help: 'replace the lockers an existing sick day keeps active',
        usage: 'day [LOCKER ...]',
        days: (1, null),
        run: (found) => _keep(days, found.rest, out),
      ),
      'remove': PoolCommand(
        help: 'make a day normal again',
        usage: '[day]',
        days: (0, 1),
        run: (found) async {
          final entry = await days.remove(_dayIn(found, days));
          out.writeln('${entry.day} is a normal day again');
          return exitOk;
        },
      ),
      'list': PoolCommand(
        help: 'every sick day, oldest first',
        run: (_) => _list(days, out),
      ),
      'check': PoolCommand(
        help:
            'exit 0 if the day is sick (with --locker: if that locker stands '
            'down), 1 if not -- for scripts',
        usage: '[day]',
        days: (0, 1),
        parser: ArgParser()
          ..addOption('locker', allowed: lockers, valueHelp: 'LOCKER'),
        run: (found) => _check(days, found, out),
      ),
      'gui': PoolCommand(
        help: 'open the sick-day picker window',
        run: (_) => openWindow(),
      ),
      'sync': PoolCommand(
        help: 'pull and push the pool now',
        run: (_) async {
          await days.pool.sync();
          out.writeln('pool synced');
          return exitOk;
        },
      ),
      'sync-quiet': PoolCommand(
        help: 'sync, but exit 0 when the network or credential is unavailable',
        run: (_) async {
          final ran = await days.pool.syncQuietly();
          out.writeln(
            ran ? 'pool synced' : 'pool not synced (no remote available)',
          );
          return exitOk;
        },
      ),
    },
  );
}

Day _dayIn(ArgResults found, SickDays days) =>
    resolveDay(found.rest.firstOrNull ?? 'today', days.pool.today);

String _kept(Set<Locker> keep) =>
    keep.isEmpty ? '' : '  keep: ${keepWire(keep).join(', ')}';

Future<int> _add(SickDays days, ArgResults found, StringSink out) async {
  final entry = await days.add(
    _dayIn(found, days),
    keep: found.multiOption('keep').map(Locker.parse).toSet(),
  );
  out.writeln('${entry.day} is now a sick day${_kept(entry.keep)}');
  return exitOk;
}

Future<int> _keep(SickDays days, List<String> rest, StringSink out) async {
  final keep = rest.skip(1).map(Locker.parse).toSet();
  final day = resolveDay(rest.first, days.pool.today);
  await days.setKept(day, keep);
  out.writeln(
    keep.isEmpty ? '$day: every locker stands down' : '$day${_kept(keep)}',
  );
  return exitOk;
}

Future<int> _list(SickDays days, StringSink out) async {
  final entries = await days.sickDays();
  if (entries.isEmpty) out.writeln('no sick days');
  for (final entry in entries) {
    final today = entry.day == days.pool.today ? '  (today)' : '';
    out.writeln('${entry.day}$today${_kept(entry.keep)}');
  }
  return exitOk;
}

Future<int> _check(SickDays days, ArgResults found, StringSink out) async {
  final day = _dayIn(found, days);
  final bool yes;
  if (found.option('locker') case final name?) {
    yes = await days.standsDown(Locker.parse(name), day);
    out.writeln('$day: $name ${yes ? 'stands down' : 'applies'}');
  } else {
    yes = await days.isSickDay(day);
    out.writeln('$day: ${yes ? 'sick day' : 'normal day'}');
  }
  return yes ? exitOk : exitRefused;
}

Future<int> _openPicker() async {
  const program = 'sickdays-picker';
  try {
    final picker = await Process.start(
      program,
      const [],
      mode: ProcessStartMode.inheritStdio,
    );
    return await picker.exitCode;
  } on ProcessException catch (error) {
    throw FileSystemException(
      'the window cannot open: ${error.message}',
      program,
    );
  }
}

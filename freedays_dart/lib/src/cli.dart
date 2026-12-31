import 'package:args/args.dart';
import 'package:freedays/src/api.dart';
import 'package:freedays/src/budget.dart';
import 'package:freedays/src/errors.dart';
import 'package:freedays/src/pool/command.dart';
import 'package:freedays/src/pool/pool.dart';
import 'package:freedays/src/pool/records.dart';
import 'package:freedays/src/pool/sync.dart';

/// Runs the command `freedays` and returns its exit code.
///
/// 0 is success or "free", 1 a refusal or "not free", 2 input that makes no
/// sense. Nothing here speaks on its own: a person asks, and a timer runs
/// `sync-quiet`, which is no failure without a network.
Future<int> runCli(
  List<String> arguments,
  FreeDays days, {
  required StringSink out,
  required StringSink err,
}) => runPoolCommand(
  arguments,
  program: 'freedays',
  description:
      'One shared pool of days on which every gate app stands down. '
      '${days.budget} per calendar year, resetting Jan 1.',
  isRefusal: (error) => error is FreeDayException,
  out: out,
  err: err,
  commands: {
    'status': PoolCommand(
      help: 'how many days are left this year',
      parser: ArgParser()..addOption('year', valueHelp: 'YEAR'),
      run: (found) => _status(days, found.option('year'), out),
    ),
    'check': PoolCommand(
      help: 'exit 0 if the day is free, 1 if it is not (for scripts)',
      usage: '[day]',
      days: (0, 1),
      run: (found) => _check(days, found.rest.firstOrNull ?? 'today', out),
    ),
    'mark': PoolCommand(
      help: 'take a day off, today or later',
      usage: 'day',
      days: (1, 1),
      parser: ArgParser()
        ..addOption('reason', defaultsTo: '', help: 'optional, never required'),
      run: (found) =>
          _mark(days, found.rest.single, found.option('reason')!, out),
    ),
    'release': PoolCommand(
      help: 'give a day back',
      usage: 'day',
      days: (1, 1),
      run: (found) => _release(days, found.rest.single, out),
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

Future<int> _status(FreeDays days, String? yearText, StringSink out) async {
  final year = yearText == null ? null : int.tryParse(yearText);
  if (yearText != null && year == null) {
    throw FormatException("argument --year: invalid int value: '$yearText'");
  }
  final now = await days.status(year: year);
  out.writeln('${now.year}: ${now.left} of ${now.budget} free days left');
  if (now.todayIsFree) {
    out.writeln('today is a free day -- every gate is standing down');
  }
  // Without --year this goes on past 31 December: a day booked for January is
  // booked in December too.
  final booked = year != null
      ? now.upcoming
      : freeDaysAfter(await days.pool.read(), days.pool.today);
  if (booked.isNotEmpty) out.writeln('booked ahead: ${booked.join(', ')}');
  return exitOk;
}

Future<int> _check(FreeDays days, String text, StringSink out) async {
  final day = resolveDay(text, days.pool.today);
  final free = await days.isFreeDay(day);
  out.writeln('$day: ${free ? 'free' : 'normal rules apply'}');
  return free ? exitOk : exitRefused;
}

Future<int> _mark(
  FreeDays days,
  String text,
  String reason,
  StringSink out,
) async {
  final day = resolveDay(text, days.pool.today);
  await days.mark(day, reason: reason);
  final left = (await days.status(year: day.year)).left;
  out.writeln('$day is now a free day ($left left in ${day.year})');
  return exitOk;
}

Future<int> _release(FreeDays days, String text, StringSink out) async {
  final day = resolveDay(text, days.pool.today);
  final entry = await days.release(day);
  final left = (await days.status(year: day.year)).left;
  final refund = entry.consumed
      ? 'not refunded (the day had already started)'
      : 'refunded';
  out.writeln('$day released, $refund -- $left left in ${day.year}');
  return exitOk;
}

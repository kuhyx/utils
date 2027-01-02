import 'dart:io';
import 'dart:math';

import 'package:earned_time/earned_time.dart';
import 'package:freedays/freedays.dart' show FreeDays;
import 'package:gatelock/src/gate_log.dart';
import 'package:gatelock/src/log_integrity.dart';
import 'package:python_compat/python_compat.dart';
import 'package:sickdays/sickdays.dart' show SickDays;

/// The gates of an evening, in this order: book, tutor, LeetCode.
const List<String> kEveningChain = ['reading', 'tutor', 'leetcode'];

/// 23:00 in minutes: no gate runs from here, whatever the day.
const int kLatestCutoff = 23 * 60;

/// This many failed gates in a row end the chain.
const int kMaxFailuresInARow = 2;

/// The exit codes of the command, and two that a gate may give.
abstract final class EveningExit {
  /// Something is unpaid (`pending`), or the chain is done (`run`).
  static const int ok = 0;

  /// Nothing to do (`pending`), or a gate stayed unpaid (`run`).
  static const int nothing = 1;

  /// `pending` could not check: the caller then locks down.
  static const int uncheckable = 2;

  /// There is no X server, so no gate was shown.
  static const int noX = 3;

  /// The user ended the evening in a gate.
  static const int endEvening = 10;
}

/// Why a whole evening has no gate.
enum StandDown {
  /// It is past the cutoff.
  late,

  /// It is a free day.
  free,

  /// It is a sick day.
  sick,
}

/// What an evening still asks for.
class EveningVerdict {
  /// The unpaid rungs [todo], or [stoodDown] and none.
  const new({this.todo = const [], this.unchecked = const [], this.stoodDown});

  /// The rungs that are not known to be paid, in order.
  final List<String> todo;

  /// Those of [todo] that could not be checked.
  final List<String> unchecked;

  /// Why nothing is asked; null on a normal evening.
  final StandDown? stoodDown;
}

/// Runs one gate command and gives its exit code; null if time ran out.
typedef GateRunner = Future<int?> Function(
  List<String> command,
  Duration timeout,
);

/// The evening gates before the night lockdown.
///
/// `pending` fails closed: what it cannot check is exit 2, and root then locks
/// down. `run` shows the gate of a rung it cannot check, as the gate decides
/// for itself, and never spins: a failed gate is not shown again that evening.
class EveningChain {
  /// The chain over the ledgers under [home].
  new({
    required this.home,
    required this.keyFile,
    required this.earned,
    required this.isFreeDay,
    required this.isSickDay,
    this.clock = DateTime.now,
    this.warn = warnOnStderr,
  });

  /// The chain over the real files of the user with the home folder [home].
  factory production(Directory home) => EveningChain(
    home: home,
    keyFile: File(kHmacKeyPath),
    // The active focus project never touches the three rungs.
    earned: EarnedTime(focus: (_) => null, log: warnOnStderr),
    isFreeDay: FreeDays(log: warnOnStderr).isFreeDay,
    isSickDay: SickDays(log: warnOnStderr).isSickDay,
  );

  /// The ledgers of the gates are under this folder.
  final Directory home;

  /// The key that signs the ledgers.
  final File keyFile;

  /// Reads the ledgers and knows the ceiling of each day.
  final EarnedTime earned;

  /// Whether a day is free: then no gate is shown.
  final Future<bool> Function(Day day) isFreeDay;

  /// Whether a day is sick: then no gate is shown.
  final Future<bool> Function(Day day) isSickDay;

  /// Tells the time.
  final DateTime Function() clock;

  /// Where problems go.
  final GateLog warn;

  /// The command that shows the gate of each rung.
  Map<String, List<String>> get gateCommands => {
    'reading': [
      '${home.path}/.local/lib/book_guard/book_guard',
      'lock',
      '--production',
      '--evening',
    ],
    'tutor': [
      '${home.path}/.local/lib/tutor-live/current/scripts/tutor_program.sh',
      'gate',
      '--production',
      '--evening',
    ],
    'leetcode': [
      '${home.path}/.local/lib/leetcode-guard/current/bin/leetcode-guard',
      '--production',
      '--evening',
    ],
  };

  /// From this minute of [day] no gate runs and nothing is pending.
  ///
  /// It is the shutdown ceiling of the day, never later than [kLatestCutoff].
  int cutoffFor(Day day) {
    final int minutes;
    try {
      minutes = earned.shutdownCeilingFor(day);
    } on Object catch (error) {
      warn('No shutdown ceiling for $day, so the cutoff is 23:00 ($error)');
      return kLatestCutoff;
    }
    return minutes < 0 ? kLatestCutoff : min(minutes, kLatestCutoff);
  }

  /// What is unpaid at [now].
  Future<EveningVerdict> evaluate(DateTime now) async {
    final local = now.toLocal();
    final day = Day.of(local);
    if (local.hour * 60 + local.minute >= cutoffFor(day)) {
      return const EveningVerdict(stoodDown: StandDown.late);
    }
    if (await isFreeDay(day)) {
      return const EveningVerdict(stoodDown: StandDown.free);
    }
    if (await isSickDay(day)) {
      return const EveningVerdict(stoodDown: StandDown.sick);
    }
    final earners = {
      for (final earner in earned.earnersFor(day)) earner.name: earner,
    };
    final todo = <String>[];
    final unchecked = <String>[];
    for (final rung in kEveningChain) {
      final earner = earners[rung];
      if (earner == null) continue;
      final paid = _paid(earner, local);
      if (paid == null) unchecked.add(rung);
      if (paid != true) todo.add(rung);
    }
    return EveningVerdict(todo: todo, unchecked: unchecked);
  }

  /// Whether the rung of [earner] has nothing to run; null for "unknown".
  bool? _paid(Earner earner, DateTime now) {
    try {
      final path = earner.ledger;
      if (path == null) return null;
      final ledger = File('${home.path}/$path');
      final day = Day.of(now);
      if (earner.name == 'tutor') {
        final units = earned.creditUnits(earner, ledger, keyFile, day);
        final most = earner.maxUnits;
        return units == null || most == null ? null : units >= most;
      }
      final done = earned.doneToday(earner, ledger, keyFile, now: now);
      return done != false || earner.name != 'leetcode'
          ? done
          : _settled(ledger, day);
    } on Object catch (error) {
      warn('Could not check the ${earner.name} rung ($error)');
      return null;
    }
  }

  /// Whether any genuine charge names [day].
  ///
  /// The escape hatch or an outage of LeetCode closes a day with a charge that
  /// pays nothing. The gate then has nothing to ask.
  bool? _settled(File ledger, Day day) {
    final key = earned.readKey(keyFile);
    final rows = earned.readRows(ledger, label: 'LeetCode', missingIsNo: false);
    if (key == null || rows == null) return null;
    return rows.whereType<Map<String, Object?>>().any(
      (row) =>
          row['kind'] == 'charge' &&
          row['day'] == '$day' &&
          rowIsGenuine(row, key),
    );
  }

  /// Gives the unpaid rungs to [say]; the exit code of `pending`.
  Future<int> pending(void Function(String line) say) async {
    final verdict = await evaluate(clock());
    if (verdict.unchecked.isNotEmpty) {
      warn('Could not check: ${verdict.unchecked.join(' ')}');
      return EveningExit.uncheckable;
    }
    if (verdict.todo.isEmpty) return EveningExit.nothing;
    say(verdict.todo.join(' '));
    return EveningExit.ok;
  }

  /// Shows the gate of each unpaid rung with [runner]; the exit code of `run`.
  Future<int> run(GateRunner runner) async {
    final skipped = <String>{};
    String? ranClean;
    var failures = 0;
    while (true) {
      final now = clock().toLocal();
      final verdict = await evaluate(now);
      if (ranClean != null) {
        if (verdict.todo.contains(ranClean)) {
          warn('The $ranClean gate said 0, but its rung is unpaid');
          skipped.add(ranClean);
          failures++;
        } else {
          failures = 0;
        }
        ranClean = null;
      }
      if (failures >= kMaxFailuresInARow) {
        warn('$failures gates failed in a row; the chain stops');
        return EveningExit.nothing;
      }
      if (verdict.stoodDown != null) return EveningExit.ok;
      final rung = verdict.todo
          .where((rung) => !skipped.contains(rung))
          .firstOrNull;
      if (rung == null) {
        return verdict.todo.isEmpty ? EveningExit.ok : EveningExit.nothing;
      }
      switch (await runner(gateCommands[rung]!, _untilCutoff(now))) {
        case null:
          warn('The $rung gate was still up at the cutoff');
          return EveningExit.ok;
        case EveningExit.endEvening:
          return EveningExit.ok;
        case EveningExit.noX:
          return EveningExit.noX;
        case 0:
          ranClean = rung;
        case final code:
          warn('The $rung gate failed with exit $code; it is skipped');
          skipped.add(rung);
          failures++;
      }
    }
  }

  Duration _untilCutoff(DateTime now) {
    final minutes = cutoffFor(Day.of(now));
    final cutoff = DateTime(now.year, now.month, now.day, 0, minutes);
    final left = cutoff.difference(now);
    const least = Duration(seconds: 1);
    return left < least ? least : left;
  }
}

/// Runs the gate [command]; when [timeout] ends, it ends the gate.
///
/// The gate is asked first and killed only if it stays past [grace]: an
/// evening that LeetCode left unpaid writes its charge while it closes.
Future<int?> runGate(
  List<String> command,
  Duration timeout, {
  Duration grace = const Duration(seconds: 10),
  GateLog warn = warnOnStderr,
}) async {
  final Process gate;
  try {
    gate = await Process.start(
      command.first,
      command.sublist(1),
      mode: ProcessStartMode.inheritStdio,
    );
  } on ProcessException catch (error) {
    warn('Cannot start ${command.first} ($error)');
    return 127;
  }
  Future<int?> within(Duration time) =>
      gate.exitCode.then<int?>((code) => code).timeout(time, onTimeout: _none);
  final code = await within(timeout);
  if (code != null) return code;
  warn('${command.first} is still up; asking it to end');
  gate.kill();
  if (await within(grace) == null) {
    warn('It did not end in ${grace.inSeconds} s; killing it');
    gate.kill(ProcessSignal.sigkill);
    await gate.exitCode;
  }
  return null;
}

int? _none() => null;

const _usage = 'usage: gatelock-evening-chain [-h] {pending,run}';

/// The command: reads [args] and gives the exit code.
///
/// [open] gives the chain. What it throws counts as a failed check.
Future<int> eveningChainMain(
  List<String> args, {
  required EveningChain Function() open,
  required void Function(String line) say,
  required void Function(String line) complain,
  GateRunner runner = runGate,
}) async {
  if (args.contains('-h') || args.contains('--help')) {
    say(_usage);
    return 0;
  }
  if (args case ['pending' || 'run']) {
    try {
      final chain = open();
      return args.first == 'pending'
          ? await chain.pending(say)
          : await chain.run(runner);
    } on Object catch (error, stack) {
      complain('The evening chain failed: $error\n$stack');
      return args.first == 'pending'
          ? EveningExit.uncheckable
          : EveningExit.nothing;
    }
  }
  complain('$_usage\nerror: one command is needed: pending or run');
  return EveningExit.uncheckable;
}

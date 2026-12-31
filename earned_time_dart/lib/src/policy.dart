import 'dart:math';

import 'package:earned_time/src/ladder.dart';
import 'package:earned_time/src/match.dart';
import 'package:python_compat/python_compat.dart';

/// The gaming time of a day before any cut or reward.
const int gamingBaseMinutes = 5 * 60;

/// The shutdown of such a day, in minutes after midnight.
const int shutdownBaseMinutes = 20 * 60;

/// The most gaming time a day can reach.
const int gamingCeilingMinutes = 8 * 60;

/// Whether an earner pays once a day or per unit.
enum EarnerKind {
  /// Once a day, from a yes or a no.
  flat,

  /// Per unit: a workout, a minute.
  counted,
}

/// What one gate pays, and what the day loses for it.
///
/// A gate with [penaltyFrom] lowers the base by exactly what it can pay back.
class Earner {
  /// An earner; see the fields.
  const Earner({
    required this.name,
    required this.label,
    required this.gamingMinutes,
    required this.shutdownMinutes,
    this.kind = EarnerKind.flat,
    this.extraShutdownMinutes = 0,
    this.penaltyFrom,
    this.ledger,
    this.match,
    this.missingLedgerIsNo = false,
    this.extraGamingMinutes = 0,
    this.maxUnits,
    this.confirmedOn,
    this.progressSource,
  });

  /// The key in the registry. screen-locker stores `<name>_bonus_date`, so a
  /// new name pays its bonus once more.
  final String name;

  /// The name for people.
  final String label;

  /// The gaming time the first unit earns.
  final int gamingMinutes;

  /// How much later the first unit moves the shutdown, before the ladder.
  final int shutdownMinutes;

  /// Whether it pays once or per unit.
  final EarnerKind kind;

  /// How much later each further unit moves it, before the ladder.
  final int extraShutdownMinutes;

  /// From this day the gaming base drops by [maxGamingMinutes]; null: never.
  final Day? penaltyFrom;

  /// The signed ledger, relative to the home directory.
  ///
  /// Null: the caller supplies the answer.
  final String? ledger;

  /// Which rows of the [ledger] count.
  final CreditMatch? match;

  /// Whether a ledger that is not there means "no", not a fault.
  final bool missingLedgerIsNo;

  /// The gaming time each further unit earns.
  final int extraGamingMinutes;

  /// The most units one day can pay; null: no limit.
  final int? maxUnits;

  /// The day kuhy saw a real session work. Null: the gate is new.
  final Day? confirmedOn;

  /// `detail.source` of the gate's signed `progress` rows; null: it has none.
  final String? progressSource;

  /// Whether it is added last and capped, without a rung or a cut.
  bool get topup => false;

  /// [units], from 0 to [maxUnits].
  int capped(int units) => min(max(0, units), maxUnits ?? max(0, units));

  /// The units of a full day: [maxUnits], or 1 without a limit.
  int get fullUnits => maxUnits == null || maxUnits == 0 ? 1 : maxUnits!;

  /// What a full day earns in gaming time: what the penalty takes off.
  int get maxGamingMinutes => gamingFor(fullUnits);

  /// Whether its cut is in force on [day].
  bool penalisedOn(Day day) => penaltyFrom != null && day >= penaltyFrom!;

  /// The gaming time that [units] earn.
  int gamingFor(int units) {
    final count = capped(units);
    return count == 0 ? 0 : gamingMinutes + (count - 1) * extraGamingMinutes;
  }

  /// How much later [units] move the shutdown on [day].
  int shutdownFor(int units, Day day) =>
      shutdownUnitsMinutes(this, capped(units), day);

  /// What makes two earners equal.
  List<Object?> get fields => [
    name,
    label,
    gamingMinutes,
    shutdownMinutes,
    kind,
    extraShutdownMinutes,
    penaltyFrom,
    ledger,
    match,
    missingLedgerIsNo,
    extraGamingMinutes,
    maxUnits,
    confirmedOn,
    progressSource,
  ];

  @override
  bool operator ==(Object other) {
    if (other is! Earner || other.runtimeType != runtimeType) return false;
    final (mine, its) = (fields, other.fields);
    for (var i = 0; i < mine.length; i++) {
      if (mine[i] != its[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(runtimeType, Object.hashAll(fields));

  @override
  String toString() => 'Earner($name)';
}

/// One signed row for each workout or rest day.
const Earner workout = Earner(
  name: 'workout',
  label: 'workout',
  gamingMinutes: 2 * 60,
  shutdownMinutes: 2 * 60,
  kind: EarnerKind.counted,
  extraShutdownMinutes: 60,
  ledger: '.local/share/workout_locker/ledger.json',
  match: workoutMatch,
  missingLedgerIsNo: true,
  confirmedOn: Day(2026, 10, 1),
  progressSource: 'workout',
);

/// leetcode-guard.
const Earner leetcode = Earner(
  name: 'leetcode',
  label: 'LeetCode',
  gamingMinutes: 60,
  shutdownMinutes: 60,
  ledger: '.local/share/leetcode_guard/ledger.json',
  match: leetcodeMatch,
  confirmedOn: Day(2026, 8, 12),
  progressSource: 'leetcode',
);

/// book-guard.
const Earner reading = Earner(
  name: 'reading',
  label: 'reading',
  gamingMinutes: 60,
  shutdownMinutes: 60,
  penaltyFrom: Day(2026, 10, 1),
  ledger: '.local/share/book_guard/ledger.json',
  match: readingMatch,
  missingLedgerIsNo: true,
  confirmedOn: Day(2026, 10, 2),
  progressSource: 'reading',
);

/// anki-guard, for days before [tutorFrom].
const Earner anki = Earner(
  name: 'anki',
  label: 'Anki',
  gamingMinutes: 30,
  shutdownMinutes: 30,
  penaltyFrom: Day(2026, 10, 6),
  ledger: '.local/share/anki_guard/ledger.json',
  match: ankiMatch,
  missingLedgerIsNo: true,
);

/// anki-guard's second quota, for days before [tutorFrom].
const Earner automation = Earner(
  name: 'automation',
  label: 'Automation',
  gamingMinutes: 30,
  shutdownMinutes: 30,
  penaltyFrom: Day(2026, 10, 6),
  ledger: '.local/share/anki_guard/automation_ledger.json',
  match: ankiMatch,
  missingLedgerIsNo: true,
);

/// The tutor: from [tutorFrom], per active minute, up to 60 a day.
const Earner tutor = Earner(
  name: 'tutor',
  label: 'Tutor',
  gamingMinutes: 1,
  extraGamingMinutes: 1,
  maxUnits: 60,
  shutdownMinutes: 1,
  extraShutdownMinutes: 1,
  kind: EarnerKind.counted,
  penaltyFrom: tutorFrom,
  ledger: '.local/share/tutor/ledger.json',
  match: tutorMatch,
  missingLedgerIsNo: true,
  // A day early: the cut starts the day after, on tutorFrom itself.
  confirmedOn: Day(2026, 10, 9),
);

/// CS2 practice: from [cs2From], up to 45 units of a day scaled to its quota.
///
/// Not confirmed: its cut starts the day after its first real credit.
const Earner cs2 = Earner(
  name: 'cs2',
  label: 'CS2 practice',
  gamingMinutes: 1,
  extraGamingMinutes: 1,
  maxUnits: 45,
  shutdownMinutes: 1,
  extraShutdownMinutes: 1,
  kind: EarnerKind.counted,
  penaltyFrom: cs2From,
  ledger: '.local/share/cs2_guard/ledger.json',
  match: cs2Match,
  missingLedgerIsNo: true,
);

/// The registry of the days before [tutorFrom], in the order of the reasons.
const List<Earner> earners = [workout, leetcode, reading, anki, automation];

/// The registry from [tutorFrom] on.
const List<Earner> tutorEarners = [workout, leetcode, reading, tutor];

/// The earner called [name]; it throws an [ArgumentError] if there is none.
Earner earnerNamed(String name, [List<Earner> among = earners]) =>
    among.where((item) => item.name == name).firstOrNull ??
    (throw ArgumentError.value(name, 'name', 'no such earner'));

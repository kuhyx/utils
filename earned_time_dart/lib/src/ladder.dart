import 'dart:math';

import 'package:earned_time/src/policy.dart';
import 'package:python_compat/python_compat.dart';

// Every date below is the day after its release, never the day itself: a rule
// that costs time must not start in the middle of a day.

/// The latest shutdown of every day before [ladderFrom]. It never changes.
const int shutdownCeilingMinutes = 23 * 60;

/// From this day the shutdown hour follows from the alarm.
const Day ladderFrom = Day(2026, 10, 10);

/// The alarm, in minutes after midnight: the ceiling is 8 hours before it.
const int wakeMinutes = 7 * 60;

/// From this day the tutor takes the place of Anki and Automation.
const Day tutorFrom = Day(2026, 10, 10);

/// From this day to [tutorFrom] Anki and Automation neither cost nor pay.
const Day ankiWaivedFrom = Day(2026, 10, 9);

/// From this day a rung pays as much as its earner pays in gaming time.
const Day unifiedFrom = Day(2026, 10, 18);

/// From this day a LeetCode review pays only the share its progress row shows.
const Day reviewProgressFrom = Day(2026, 11, 24);

/// From this day the ceiling is [earlyMinutes] earlier.
const Day earlyFrom = Day(2026, 12, 14);

/// How much earlier the ceiling is from [earlyFrom]: 22:30.
const int earlyMinutes = 30;

/// How much earlier it is from the first day the alarm rings at 07:00: 22:00.
const int sevenMinutes = 60;

/// From this day CS2 practice earns.
const Day cs2From = Day(2026, 12, 15);

/// The step of one earner on the shutdown ladder.
class Rung {
  /// A step whose first unit pays [first] minutes.
  const Rung(this.first, {this.extra = 0, this.steps = const []});

  /// What the first unit pays.
  final int first;

  /// What each further unit pays once [steps] has run out.
  final int extra;

  /// What the second unit pays, the third and so on, if they differ.
  final List<int> steps;

  /// What the second unit pays.
  int get second => steps.firstOrNull ?? extra;

  /// What [units] pay together.
  int minutes(int units) {
    if (units <= 0) return 0;
    final further = units - 1;
    final listed = steps.take(further).fold(0, (sum, step) => sum + step);
    return first + listed + max(0, further - steps.length) * extra;
  }
}

/// The rungs from [ladderFrom], by the name of the earner.
const Map<String, Rung> ladder = {
  'workout': Rung(110),
  'leetcode': Rung(50),
  'reading': Rung(30),
  'anki': Rung(25),
  'automation': Rung(25),
};

/// The rungs from [tutorFrom].
const Map<String, Rung> tutorLadder = {
  'workout': Rung(110),
  'leetcode': Rung(50),
  'reading': Rung(30),
  'tutor': Rung(1, extra: 1),
};

/// The rungs from [unifiedFrom].
const Map<String, Rung> unifiedLadder = {
  'workout': Rung(120),
  'leetcode': Rung(60),
  'reading': Rung(60),
  'tutor': Rung(1, extra: 1),
};

/// The rungs from [cs2From].
const Map<String, Rung> cs2Ladder = {
  ...unifiedLadder,
  'cs2': Rung(1, extra: 1),
};

/// Whether the shutdown hour of [day] follows the ladder.
bool onLadder(Day day) => day >= ladderFrom;

/// The rungs of [day]; null before the ladder.
Map<String, Rung>? ladderFor(Day day) {
  if (!onLadder(day)) return null;
  if (day >= cs2From) return cs2Ladder;
  if (day >= unifiedFrom) return unifiedLadder;
  return day >= tutorFrom ? tutorLadder : ladder;
}

/// How much later the first unit of [item] moves the shutdown on [day].
int shutdownMinutesFor(Earner item, Day day) =>
    ladderFor(day)?[item.name]?.first ?? item.shutdownFor(1, day);

/// How much later the second unit moves it (counted earners only).
int extraShutdownMinutesFor(Earner item, Day day) =>
    ladderFor(day)?[item.name]?.second ??
    item.shutdownFor(2, day) - item.shutdownFor(1, day);

/// What [units] earn on [day]; the caller has already capped them.
int shutdownUnitsMinutes(Earner item, int units, Day day) {
  if (units <= 0) return 0;
  return ladderFor(day)?[item.name]?.minutes(units) ??
      item.shutdownMinutes + (units - 1) * item.extraShutdownMinutes;
}

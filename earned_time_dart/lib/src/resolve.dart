import 'dart:math' show max, min;

import 'package:earned_time/src/core.dart';
import 'package:earned_time/src/focus.dart';
import 'package:earned_time/src/ladder.dart';
import 'package:earned_time/src/leisure.dart';
import 'package:earned_time/src/maturity.dart';
import 'package:earned_time/src/policy.dart';
import 'package:earned_time/src/progress.dart';
import 'package:earned_time/src/registry.dart';
import 'package:earned_time/src/review.dart';
import 'package:python_compat/python_compat.dart';

/// 20:00: the shutdown of a sick day before what it earned, until
/// [sickNormalFrom].
const int sickShutdownFloorMinutes = 20 * 60;

/// The first day a sick mark leaves the shutdown alone.
const Day sickNormalFrom = Day(2027, 1, 1);

/// What a day gets that earned nothing, after every cut in force.
typedef Base = ({int gamingMinutes, int shutdownMinutes});

/// What one earner added.
class Term {
  /// See the fields.
  const Term(
    this.earner,
    this.answer,
    this.gamingMinutes,
    this.shutdownMinutes, {
    this.progress,
  });

  /// The earner.
  final Earner earner;

  /// Its units; null: could not check, or no answer.
  final int? answer;

  /// The gaming time it earned.
  final int gamingMinutes;

  /// How much later it moved the shutdown.
  final int shutdownMinutes;

  /// The progress it was paid a share of; null if it was paid by the answer.
  final Progress? progress;
}

/// The gaming time and the shutdown of one day, and what earned them.
class Resolution {
  /// See the fields.
  const Resolution({
    required this.day,
    required this.base,
    required this.terms,
    required this.gamingMinutes,
    required this.shutdownMinutes,
    required this.sick,
    required this.sickLiftMinutes,
    required this.gamingEnforced,
  });

  /// The day.
  final Day day;

  /// What it gets for nothing.
  final Base base;

  /// One term for each earner, in the order of the registry.
  final List<Term> terms;

  /// Base and terms, up to the gaming cap.
  final int gamingMinutes;

  /// Base and terms up to the ceiling, higher on a sick day.
  final int shutdownMinutes;

  /// Whether it was a sick day.
  final bool sick;

  /// How far the sick day raised [shutdownMinutes].
  final int sickLiftMinutes;

  /// Whether there is a gaming budget; if not, do not enforce
  /// [gamingMinutes].
  final bool gamingEnforced;

  /// The term of the earner called [name]; an [ArgumentError] without one.
  Term term(String name) =>
      terms.where((term) => term.earner.name == name).firstOrNull ??
      (throw ArgumentError.value(name, 'name', 'no such term'));
}

/// What a cut takes off the gaming base: all that [item] can pay back.
int gamingCut(Earner item) =>
    item is FocusEarner ? item.cutGamingMinutes : item.maxGamingMinutes;

/// Whether the cut of [item] is in force on [day].
///
/// Without [firstCredits] only its registered day counts. An earner that is
/// missing from them waits for the day after kuhy confirmed it.
bool isPenalised(Earner item, Day day, Map<String, Day?>? firstCredits) {
  if (firstCredits == null) return item.penalisedOn(day);
  final start = firstCredits.containsKey(item.name)
      ? penaltyStart(item, firstCredits[item.name])
      : confirmedStart(item);
  return start != null && day >= start;
}

/// Adds up a day. Every app asks here, so no two can disagree.
extension Resolver on EarnedTime {
  /// The shutdown of a [day] that earned nothing; [cut]: the cuts in force.
  ///
  /// On the ladder it is the ceiling minus all that the earners can pay. A
  /// gate whose cut has not started does not lower it, nor does a top-up.
  int shutdownFloor(Day day, List<Earner> registry, List<Earner> cut) {
    if (!onLadder(day)) {
      return cut.fold(
        shutdownBaseMinutes,
        (left, item) => left - item.shutdownMinutes,
      );
    }
    final rungs = registry.where(
      (item) => !item.topup && (item.penaltyFrom == null || cut.contains(item)),
    );
    return rungs.fold(
      shutdownCeilingFor(day),
      (left, item) => left - item.shutdownFor(item.fullUnits, day),
    );
  }

  /// What [day] gets for nothing.
  ///
  /// [firstCredits] (by earner name) can only delay a cut. [leisure]: null
  /// asks the switch file, true and false force the new or the old base.
  Base baseFor(
    Day? day, {
    List<Earner>? among,
    Map<String, Day?>? firstCredits,
    bool? leisure,
  }) {
    final target = day ?? today;
    return _base(
      target,
      among ?? earnersFor(target),
      firstCredits,
      leisure: leisure ?? leisureActive(target),
    );
  }

  Base _base(
    Day day,
    List<Earner> registry,
    Map<String, Day?>? firstCredits, {
    required bool leisure,
  }) {
    final cut = [
      for (final item in registry)
        if (isPenalised(item, day, firstCredits)) item,
    ];
    return (
      gamingMinutes: cut.fold(
        baseMinutes(leisure: leisure),
        (left, item) => left - gamingCut(item),
      ),
      shutdownMinutes: shutdownFloor(day, registry, cut),
    );
  }

  /// What [earner] pays on [day] for [answer] units; null: could not check.
  ///
  /// A yes pays in full. A no pays the share that [progress] shows. A review
  /// is the exception: from [reviewProgressFrom] only a yes pays, and only by
  /// its progress.
  Term termFor(Earner earner, Day day, int? answer, {Progress? progress}) {
    final units = answer == null ? null : max(0, answer);
    if (earner is ReviewEarner) {
      if (day < reviewProgressFrom) return _paid(earner, units, day);
      if (units == null || units == 0) return Term(earner, units, 0, 0);
      if (progress != null) return _share(earner, units, day, progress);
      log(
        '${earner.label} credited with no progress row on $day; '
        'it pays nothing',
      );
      return Term(earner, units, 0, 0);
    }
    if (progress != null && units == 0) {
      return _share(earner, units, day, progress);
    }
    return _paid(earner, units, day);
  }

  Term _paid(Earner earner, int? units, Day day) => Term(
    earner,
    units,
    earner.gamingFor(units ?? 0),
    earner.shutdownFor(units ?? 0, day),
  );

  Term _share(Earner earner, int? units, Day day, Progress progress) => Term(
    earner,
    units,
    shareMinutes(earner.gamingFor(1), progress.done, progress.target),
    shareMinutes(
      shutdownMinutesFor(earner, day),
      progress.done,
      progress.target,
    ),
    progress: progress,
  );

  /// The shutdown of a sick [day] that earned [paidMinutes].
  int sickShutdownFrom(int paidMinutes, Day day) =>
      min(shutdownCeilingFor(day), sickShutdownFloorMinutes + paidMinutes);

  int _sickOr(int earned, List<Term> terms, Day day) {
    if (day >= sickNormalFrom) return earned;
    final gaming = gamingEnforced(day);
    var paid = 0;
    var topup = 0;
    for (final term in terms) {
      if (term.earner.topup) {
        topup += term.shutdownMinutes;
      } else {
        paid += gaming ? term.gamingMinutes : term.shutdownMinutes;
      }
    }
    final lifted = sickShutdownFrom(paid, day) + topup;
    return max(earned, min(shutdownCeilingFor(day), lifted));
  }

  /// The gaming time and the shutdown of [day], today by default.
  ///
  /// [answers] gives the units by earner name, null for "could not check". An
  /// earner without an answer earns nothing, and that is logged; a name that
  /// no registry has throws an [ArgumentError]. [sick] raises the shutdown to
  /// 20:00 plus what the day earned, until [sickNormalFrom]. [firstCredits]
  /// and [leisure] are as in [baseFor], [progress] as in [termFor].
  Resolution resolve(
    Map<String, int?> answers, {
    Day? day,
    List<Earner>? among,
    Map<String, Day?>? firstCredits,
    bool sick = false,
    bool? leisure,
    Map<String, Progress> progress = const {},
  }) {
    final target = day ?? today;
    final registry = among ?? earnersFor(target);
    final known = {
      for (final item in [...registry, ...allEarners()]) item.name,
    };
    final unknown = answers.keys.toSet().difference(known).toList()..sort();
    if (unknown.isNotEmpty) {
      throw ArgumentError('not registered earners: ${unknown.join(', ')}');
    }
    // One read of the switch file, so base and cap cannot disagree.
    final onLeisure = leisure ?? leisureActive(target);
    final base = _base(target, registry, firstCredits, leisure: onLeisure);
    final terms = [
      for (final item in registry) _term(item, answers, target, progress),
    ];
    int total(int from, int Function(Term) pay) =>
        terms.fold(from, (sum, term) => sum + pay(term));
    final earned = min(
      shutdownCeilingFor(target),
      total(base.shutdownMinutes, (term) => term.shutdownMinutes),
    );
    final shutdown = sick ? _sickOr(earned, terms, target) : earned;
    return Resolution(
      day: target,
      base: base,
      terms: terms,
      gamingMinutes: min(
        ceilingMinutes(leisure: onLeisure),
        total(base.gamingMinutes, (term) => term.gamingMinutes),
      ),
      shutdownMinutes: shutdown,
      sick: sick,
      sickLiftMinutes: shutdown - earned,
      gamingEnforced: gamingEnforced(target),
    );
  }

  Term _term(
    Earner item,
    Map<String, int?> answers,
    Day day,
    Map<String, Progress> progress,
  ) {
    if (!answers.containsKey(item.name)) {
      log('No answer for the ${item.label} earner; it earns nothing today');
    }
    return termFor(
      item,
      day,
      answers[item.name],
      progress: progress[item.name],
    );
  }
}

/// Turns a yes or no into units: `library.doneToday(...).units`.
extension AnswerUnits on bool? {
  /// 1, 0, or null for "could not check".
  int? get units => switch (this) {
    null => null,
    true => 1,
    false => 0,
  };
}

import 'package:earned_time/src/core.dart';
import 'package:earned_time/src/focus.dart';
import 'package:earned_time/src/ladder.dart';
import 'package:earned_time/src/policy.dart';
import 'package:earned_time/src/review.dart';
import 'package:python_compat/python_compat.dart';

/// Which earners a day has.
extension Registry on EarnedTime {
  /// The earners of [day], today by default.
  ///
  /// The dates never change how an old day was counted. An active focus
  /// project takes the place of the gates it names.
  List<Earner> earnersFor([Day? day]) {
    final target = day ?? today;
    if (target < ankiWaivedFrom) return oldRegistry;
    if (target < tutorFrom) {
      return [
        for (final item in oldRegistry)
          if (item.name != 'anki' && item.name != 'automation') item,
      ];
    }
    final joined = [
      ...tutorRegistry,
      if (target >= cs2From && !tutorRegistry.contains(cs2)) cs2,
      if (target >= reviewFrom && !tutorRegistry.contains(review)) review,
    ];
    return withFocus(joined, activeProject(target), target);
  }

  /// Every earner of every day, once each, the oldest registry first.
  ///
  /// For a reader that watches all ledgers.
  List<Earner> allEarners() =>
      {...oldRegistry, ...tutorRegistry, cs2, review, focusWatch}.toList();
}

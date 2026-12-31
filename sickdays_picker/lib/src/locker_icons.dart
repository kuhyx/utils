import 'package:material_ui/material_ui.dart';
import 'package:sickdays/sickdays.dart';

/// How a locker looks: the window has no words, so it is a pictogram.
extension LockerIcon on Locker {
  /// The pictogram, the one of the phone.
  IconData get icon => switch (this) {
    Locker.workout => Icons.fitness_center,
    Locker.leetcode => Icons.code,
    Locker.book => Icons.menu_book,
    Locker.diet => Icons.restaurant,
    Locker.alarm => Icons.alarm,
    Locker.focus => Icons.center_focus_strong,
  };
}

/// The fill of a sick day: `cat-2` of the design system, as on the phone.
///
/// The categorical ramp has no warm colours, so a sick day never looks like a
/// free day, a success or an error.
const Color sickColor = Color(0xFF398FC0);

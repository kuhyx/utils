import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sickdays/sickdays.dart';

/// Why a day cannot be written now.
///
/// The window shows the icon; the reason in words goes to the log.
enum DayBlock {
  /// The day has passed.
  past(Icons.lock_outline),

  /// The day is a free day, and no date is in both pools.
  free(Icons.do_not_disturb_on_outlined),

  /// The pool of free days cannot be read.
  unavailable(Icons.warning_amber),

  /// The library refused the write, or the disk did.
  refused(Icons.warning_amber),

  /// An earlier write is still on its way to the server.
  busy(Icons.hourglass_empty);

  const DayBlock(this.icon);

  /// What the window shows.
  final IconData icon;

  /// The colour of [icon] in the theme of [context].
  Color colorIn(BuildContext context) => this == past
      ? Theme.of(context).colorScheme.onSurfaceVariant
      : context.statusColors.danger;

  /// Why the pool of free days forbids that [day] becomes sick, or null.
  ///
  /// "Could not check" forbids it too: it must not pass as "not free".
  static Future<DayBlock?> ofFreeDay(SickDays days, Day day) async {
    try {
      return await days.isFreeDay(day) ? free : null;
    } on Exception catch (error) {
      days.pool.log('free-day check unavailable: $error');
      return unavailable;
    }
  }
}

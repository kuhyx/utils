import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sickdays/sickdays.dart';
import 'package:sickdays_picker/src/locker_icons.dart';

/// One month, Monday first, with the sick days marked.
///
/// A past day keeps its mark, but faded, and cannot be picked. Today can.
class MonthCalendar extends StatelessWidget {
  /// The month that starts on [month].
  const MonthCalendar({
    required this.month,
    required this.today,
    required this.sick,
    required this.onDay,
    required this.onMonth,
    super.key,
  });

  /// The first day of the month.
  final Day month;

  /// The day today.
  final Day today;

  /// The lockers that each sick day keeps.
  final Map<Day, Set<Locker>> sick;

  /// Called with the day that was picked.
  final ValueChanged<Day> onDay;

  /// Called with the first day of the month to go to.
  final ValueChanged<Day> onMonth;

  /// The month [step] months after [month], or null outside the range.
  ///
  /// The range is that of the phone: January this year to December next year.
  Day? _month(int step) {
    final index = month.year * 12 + month.month - 1 + step;
    final target = Day(index ~/ 12, index % 12 + 1, 1);
    return target.year < today.year || target.year > today.year + 1
        ? null
        : target;
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Row(
        children: [
          _step(-1, Icons.chevron_left, 'Previous'),
          Expanded(
            child: Text(
              '$month'.substring(0, 7),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          _step(1, Icons.chevron_right, 'Next'),
        ],
      ),
      Row(
        children: [
          for (var weekday = 1; weekday <= 7; weekday++)
            Expanded(
              child: Center(
                child: AppDot(
                  hollow: weekday >= DateTime.saturday,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: AppSpacing.xs),
      GridView.count(
        crossAxisCount: DateTime.daysPerWeek,
        shrinkWrap: true,
        // The window scrolls as a whole.
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: AppSpacing.xs,
        crossAxisSpacing: AppSpacing.xs,
        children: [
          for (var blank = 1; blank < month.weekday; blank++)
            const SizedBox.shrink(),
          for (var day = month; day.month == month.month; day += 1)
            _cell(context, day),
        ],
      ),
    ],
  );

  Widget _step(int step, IconData icon, String label) {
    final target = _month(step);
    return IconButton(
      icon: Icon(icon, semanticLabel: label),
      onPressed: target == null ? null : () => onMonth(target),
    );
  }

  Widget _cell(BuildContext context, Day day) {
    final scheme = Theme.of(context).colorScheme;
    final kept = sick[day];
    final isWorkday =
        day.weekday >= DateTime.tuesday && day.weekday <= DateTime.thursday;
    return AppDayCell(
      '${day.day}',
      key: ValueKey('day-$day'),
      label: [
        '$day',
        if (kept != null) 'sick',
        for (final locker in kept ?? const <Locker>{}) locker.name,
      ].join(' '),
      onTap: day < today ? null : () => onDay(day),
      today: day == today,
      muted: day < today,
      color: kept != null
          ? sickColor
          : isWorkday
          ? scheme.onSurfaceVariant
          : null,
      below: kept == null || kept.isEmpty
          ? null
          : AppDot(color: scheme.onSurface),
    );
  }
}

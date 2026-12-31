import 'package:earned_time/src/policy.dart';
import 'package:python_compat/python_compat.dart';

/// From this day nothing limits gaming: only the shutdown hour is earned.
///
/// Gaming minutes still get a number, for the history and the shadow budget.
const Day gamingUnlimitedFrom = Day(2026, 11, 16);

/// Whether [day] has a gaming budget; if not, a caller must lift the limit.
///
/// The caller passes the gaming day, which starts at 06:00.
bool gamingEnforced(Day day) => day < gamingUnlimitedFrom;

/// The first day of the leisure budget when its switch file names none.
const Day leisureParked = Day(2027, 1, 1);

/// The switch file of the leisure budget: one `YYYY-MM-DD` line of root.
const String leisureSwitchPath = '/etc/leisure-watch/leisure_from';

/// The gaming base on the leisure budget, which covers all play on the PC.
const int leisureBaseMinutes = 7 * 60;

/// The gaming cap on the leisure budget.
const int leisureCeilingMinutes = 10 * 60;

/// The switch file of the 07:00 alarm. Without it that day never comes.
const String sevenSwitchPath = '/etc/wake-alarm/seven_from';

/// The gaming base before any cut.
int baseMinutes({required bool leisure}) =>
    leisure ? leisureBaseMinutes : gamingBaseMinutes;

/// The gaming cap.
int ceilingMinutes({required bool leisure}) =>
    leisure ? leisureCeilingMinutes : gamingCeilingMinutes;

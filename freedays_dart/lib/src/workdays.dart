import 'package:python_compat/python_compat.dart';

/// The weekly workdays, as [DateTime.weekday] counts them.
///
/// Every gate reads this one list, so the gates cannot disagree. Each gives it
/// its own meaning: a softer lock, a cheaper price, a fixed alarm.
const Set<int> workdays = {
  DateTime.tuesday,
  DateTime.wednesday,
  DateTime.thursday,
};

/// Whether [day] is a Tuesday, a Wednesday or a Thursday.
bool isWorkday(Day day) => workdays.contains(day.weekday);

import 'package:crdt_sync/crdt_sync.dart';
import 'package:python_compat/python_compat.dart';

/// The state of a day that was given back.
///
/// Giving back writes this instead of a deletion: a deletion in the log is
/// final, so the date could never be marked again.
const String cleared = 'cleared';

/// The text in the field [name] of [record]; empty when there is none.
String textField(Record record, String name) => switch (record.fields[name]) {
  (final String text, _) => text,
  _ => '',
};

/// Whether [record] is in [state] now.
///
/// A deleted record is in no state. No pool writes one, but a log from a later
/// version might, and then the normal rules apply.
bool hasState(Record record, String state) =>
    !record.deleted && textField(record, 'state') == state;

/// The date that is the id of [record], or null for junk.
Day? dayOf(Record record) => Day.tryParse(pythonStrip(record.id));

/// The dates of the records that pass [test], oldest first.
List<Day> daysWhere(Log log, bool Function(Record record) test) => [
  for (final record in log.values)
    if (test(record)) ?dayOf(record),
]..sort();

/// The greatest clock that [node] gave to a field of [log].
///
/// A new clock starts from it, so a write never loses to an earlier write of
/// the same device.
Hlc? latestClock(Log log, String node) {
  Hlc? latest;
  for (final record in log.values) {
    for (final (_, clock) in record.fields.values) {
      if (clock.nodeId == node && (latest == null || clock > latest)) {
        latest = clock;
      }
    }
  }
  return latest;
}

/// The record of [day] with [fields], all on one [clock].
///
/// One clock keeps the fields of one change together: two devices that change
/// a day at once never end with the state of one and the reason of the other.
Record recordOf(Day day, Map<String, Object?> fields, Hlc clock) => Record(
  id: '$day',
  fields: fields.map((name, value) => MapEntry(name, (value, clock))),
);

/// Reads a day as a person types it: a date, `today` or `tomorrow`.
///
/// It throws a [FormatException] for anything else.
Day resolveDay(String text, Day today) => switch (pythonStrip(
  text,
).toLowerCase()) {
  'today' => today,
  'tomorrow' => today + 1,
  _ =>
    Day.tryParse(pythonStrip(text)) ??
        (throw FormatException('not a YYYY-MM-DD date: ${pythonReprOf(text)}')),
};

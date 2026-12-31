import 'package:crdt_sync/crdt_sync.dart';
import 'package:freedays/src/pool/records.dart';
import 'package:python_compat/python_compat.dart';

/// The state of a free day in the log.
const String stateFree = 'free';

/// What the pool says about one day.
class FreeDay {
  /// The entry of [day].
  const FreeDay({
    required this.day,
    required this.isFree,
    this.consumed = false,
    this.actor = '',
    this.reason = '',
  });

  /// The date.
  final Day day;

  /// Whether the gates stand down on it.
  final bool isFree;

  /// Whether the day came while it was free: then it stays spent.
  final bool consumed;

  /// The device that changed it last.
  final String actor;

  /// Free text. No one has to give a reason.
  final String reason;
}

/// Whether [record] marks its day as free now.
bool isFreeRecord(Record record) => hasState(record, stateFree);

/// Whether the day of [record] is spent, whatever its state is.
///
/// The value came from JSON, and Python's truth of a value decides.
bool isConsumedRecord(Record record) => switch (record.fields['consumed']) {
  (final value, _) => switch (value) {
    null || false || 0 || '' => false,
    List(isEmpty: true) || Map(isEmpty: true) => false,
    _ => true,
  },
  null => false,
};

/// The entry in [record], or null when its id is not a date.
FreeDay? freeDayOf(Record record) => switch (dayOf(record)) {
  final day? => FreeDay(
    day: day,
    isFree: isFreeRecord(record),
    consumed: isConsumedRecord(record),
    actor: textField(record, 'actor'),
    reason: textField(record, 'reason'),
  ),
  null => null,
};

/// The record of [entry], written at [clock].
Record recordOfFreeDay(FreeDay entry, Hlc clock) => recordOf(entry.day, {
  'state': entry.isFree ? stateFree : cleared,
  'consumed': entry.consumed,
  'actor': entry.actor,
  'reason': entry.reason,
}, clock);

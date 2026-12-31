import 'package:crdt_sync/crdt_sync.dart';

/// Something that locks or rings, and that a sick day may keep active.
///
/// The names are in the log and on the server: never rename one.
enum Locker {
  /// The workout lock.
  workout,

  /// The daily LeetCode problem.
  leetcode,

  /// The daily reading.
  book,

  /// The photo of each meal.
  diet,

  /// The phone, the ring on the PC, the self-wake and the penalty: one alarm.
  alarm,

  /// The daily minutes of the focus project.
  focus;

  /// The locker with the id [name].
  ///
  /// It throws a [FormatException] for an id that no locker has.
  static Locker parse(String name) =>
      values.asNameMap()[name] ??
      (throw FormatException(
        "unknown locker '$name'; expected one of "
        '${[for (final locker in values) locker.name].join(', ')}',
      ));
}

/// [keep] as the log holds it.
///
/// It is sorted, as the server compares a hash of the text: two devices with
/// one set must write the same bytes.
List<String> keepWire(Set<Locker> keep) =>
    [for (final locker in keep) locker.name]..sort();

/// The lockers that the day of [record] keeps active.
///
/// It means something only while the day is sick. A record without the field
/// keeps none, and so does a field older than the state: an old client added
/// the day again without it. A field that is not a list of texts keeps every
/// locker, so the locks apply, and [log] hears of it. An unknown id is skipped:
/// a later version may have more lockers.
Set<Locker> readKeep(Record record, void Function(String line) log) {
  final field = record.fields['keep'];
  if (field == null) return const {};
  final (value, clock) = field;
  final state = record.fields['state'];
  if (state != null && clock < state.$2) return const {};
  if (value is! List || !value.every((id) => id is String)) {
    log(
      'sick day ${record.id} has a malformed keep field $value '
      '-- every locker applies',
    );
    return Locker.values.toSet();
  }
  return {
    for (final locker in Locker.values)
      if (value.contains(locker.name)) locker,
  };
}

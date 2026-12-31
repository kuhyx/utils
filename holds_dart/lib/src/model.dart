import 'package:holds/src/wall.dart';

/// A hold was refused by the ratchet rules, or the file cannot be trusted.
class HoldsException implements Exception {
  /// Creates the exception with a [message] for the user.
  const HoldsException(this.message);

  /// What went wrong.
  final String message;

  @override
  String toString() => 'HoldsException: $message';
}

/// One declared window during which every gate stands down.
class Hold {
  /// A hold from [start] up to [end], in local time.
  Hold({
    required String id,
    required DateTime start,
    required DateTime end,
    required String reason,
    required DateTime created,
  }) : this.wall(
         id: id,
         wallStart: toWall(start),
         wallEnd: toWall(end),
         reason: reason,
         wallCreated: toWall(created),
       );

  /// Internal: a hold whose times are already wall-clock times (`wall.dart`).
  const Hold.wall({
    required this.id,
    required this.wallStart,
    required this.wallEnd,
    required this.reason,
    required this.wallCreated,
  });

  /// Internal: reads a row of the file.
  ///
  /// Throws a [FormatException] if it is malformed.
  factory Hold.fromRow(Object? row) {
    if (row is! Map<String, Object?>) {
      throw FormatException('a hold is not an object', row);
    }
    Object? field(String key) => row.containsKey(key)
        ? row[key]
        : throw FormatException("a hold has no '$key'");
    DateTime time(String key) {
      final value = field(key);
      if (value is String) return parseWall(value);
      throw FormatException("'$key' is not a time", value);
    }

    return Hold.wall(
      id: '${field('id')}',
      wallStart: time('start'),
      wallEnd: time('end'),
      reason: '${field('reason')}',
      wallCreated: time('created'),
    );
  }

  /// `YYYYMMDDTHHMM-<slug of the reason>`.
  final String id;

  /// Why the hold was declared.
  final String reason;

  /// Internal: [start] as the clock shows it.
  final DateTime wallStart;

  /// Internal: [end] as the clock shows it.
  final DateTime wallEnd;

  /// Internal: [created] as the clock shows it.
  final DateTime wallCreated;

  /// The first moment of the hold, local time.
  DateTime get start => fromWall(wallStart);

  /// The first moment after the hold, local time.
  DateTime get end => fromWall(wallEnd);

  /// When the hold was declared, local time.
  DateTime get created => fromWall(wallCreated);

  /// Whether [now] is in the hold; [end] itself is not.
  bool contains(DateTime now) => containsWall(toWall(now));

  /// Internal: [contains] for a wall-clock time.
  bool containsWall(DateTime wall) =>
      !wall.isBefore(wallStart) && wall.isBefore(wallEnd);

  /// The row of the file; start and end are whole minutes.
  Map<String, String> toRow() => {
    'id': id,
    'start': isoMinutes(wallStart),
    'end': isoMinutes(wallEnd),
    'reason': reason,
    'created': isoSeconds(wallCreated),
  };

  @override
  bool operator ==(Object other) =>
      other is Hold &&
      other.id == id &&
      other.wallStart == wallStart &&
      other.wallEnd == wallEnd &&
      other.reason == reason &&
      other.wallCreated == wallCreated;

  @override
  int get hashCode => Object.hash(id, wallStart, wallEnd, reason, wallCreated);

  @override
  String toString() =>
      'Hold($id, ${isoMinutes(wallStart)} to '
      '${isoMinutes(wallEnd)})';
}

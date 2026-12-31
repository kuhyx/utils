/// Ratchet rules for new holds: only ever stricter, never an escape hatch.
library;

import 'package:holds/src/model.dart';
import 'package:holds/src/wall.dart';

/// The longest hold.
const Duration maxDuration = Duration(hours: 15);

/// How many holds may start in one ISO week.
const int maxPerWeek = 3;

/// How long before its start a hold must be declared.
const Duration minLead = Duration(minutes: 30);

/// The shortest reason, in characters.
const int minReason = 10;

// What Python's str.strip() removes; trim() differs on U+001C to U+001F and
// on the byte order mark.
const String _space =
    r'[\t-\r\x1c-\x20\x85\xa0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000]';
final RegExp _edges = RegExp('^$_space+|$_space+\$');

/// Throws a [HoldsException] on any violation; returns the stripped reason.
///
/// All times are wall-clock times.
String validate(
  List<Hold> existing,
  DateTime start,
  DateTime end,
  String reason,
  DateTime now,
) {
  bool whole(DateTime t) =>
      t.second == 0 && t.millisecond == 0 && t.microsecond == 0;
  if (!whole(start) || !whole(end)) {
    throw const HoldsException('start and end must be whole minutes');
  }
  if (!end.isAfter(start)) {
    throw const HoldsException('end must be after start');
  }
  if (end.difference(start) > maxDuration) {
    throw const HoldsException('a hold may last at most 15 h');
  }
  if (start.isBefore(now.add(minLead))) {
    throw const HoldsException('a hold must start at least 30 min from now');
  }
  final clean = reason.replaceAll(_edges, '');
  if (clean.runes.length < minReason) {
    throw const HoldsException('reason must be at least $minReason chars');
  }
  if (existing.any(
    (h) => h.wallStart.isBefore(end) && start.isBefore(h.wallEnd),
  )) {
    throw const HoldsException('hold would overlap an existing hold');
  }
  final week = isoWeek(start);
  if (existing.where((h) => isoWeek(h.wallStart) == week).length >=
      maxPerWeek) {
    throw const HoldsException('at most $maxPerWeek holds per ISO week');
  }
  return clean;
}

/// `YYYYMMDDTHHMM-<slug>`, with `-2`, `-3` and so on if that is taken.
String makeId(List<Hold> existing, DateTime start, String reason) {
  final dashes = RegExp(r'^-+|-+$');
  var slug = reason
      .toLowerCase()
      .replaceAll(RegExp('[^a-z0-9]+'), '-')
      .replaceAll(dashes, '');
  if (slug.length > 40) slug = slug.substring(0, 40).replaceAll(dashes, '');
  final base = '${compact(start)}-${slug.isEmpty ? 'hold' : slug}';
  final taken = {for (final hold in existing) hold.id};
  var candidate = base;
  for (var n = 2; taken.contains(candidate); n++) {
    candidate = '$base-$n';
  }
  return candidate;
}

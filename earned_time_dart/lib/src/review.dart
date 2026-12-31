import 'dart:io';

import 'package:earned_time/src/core.dart';
import 'package:earned_time/src/evidence.dart';
import 'package:earned_time/src/ledger.dart';
import 'package:earned_time/src/match.dart';
import 'package:earned_time/src/policy.dart';
import 'package:python_compat/python_compat.dart';

/// From this day a LeetCode review earns a top-up.
const Day reviewFrom = Day(2026, 11, 23);

/// How much later the first paid review of a day moves the shutdown.
const int reviewShutdownMinutes = 20;

/// `detail.source` of the coach's review rows.
const String reviewSource = 'leetcode-coach-review';

/// The coach's ledger, relative to the home directory.
const String reviewLedger = '.local/share/leetcode-coach/review_ledger.json';

/// The ledger of leetcode-guard, relative to the home directory.
const String guardLedger = '.local/share/leetcode_guard/ledger.json';

/// How old the accepted solution may be when its review ends.
const int acceptedLookbackDays = 14;

/// The earner of reviews: added last, up to the ceiling, never a cut.
class ReviewEarner extends Earner {
  /// See the fields of [Earner].
  const ReviewEarner({
    required super.name,
    required super.label,
    required super.gamingMinutes,
    required super.shutdownMinutes,
    super.ledger,
    super.match,
    super.missingLedgerIsNo,
    super.progressSource,
    super.confirmedOn,
  });

  @override
  bool get topup => true;
}

/// A LeetCode review with the coach.
const ReviewEarner review = ReviewEarner(
  name: 'review',
  label: 'Review',
  gamingMinutes: 0,
  shutdownMinutes: reviewShutdownMinutes,
  ledger: reviewLedger,
  match: reviewMatch,
  missingLedgerIsNo: true,
  progressSource: 'review',
);

/// A review counts on the day it ended (`finished_at`).
///
/// A row without that time falls back to its `day`, but still pays nothing:
/// see [ReviewReader.paidReviews].
const CreditMatch reviewMatch = CreditMatch(_review);

bool _review(Row row, Window window, Log log) {
  final detail = _detail(row);
  if (detail['source'] != reviewSource) return false;
  final stamp = pythonFloatOf(detail['finished_at']);
  if (stamp != null) return window.start <= stamp && stamp <= window.end;
  return row['day'] == dayOfSeconds(window.start).toString();
}

Map<String, Object?> _detail(Row row) => switch (row['detail']) {
  final Map<String, Object?> detail => detail,
  _ => const {},
};

String? _slug(Row row) => switch (_detail(row)['title_slug']) {
  final String slug when slug.isNotEmpty => slug,
  _ => null,
};

/// The guard's ledger under the home that holds [ledger].
///
/// Null if [ledger] does not end in the path that [earner] gives.
File? guardLedgerFor(File ledger, Earner earner) {
  List<String> partsOf(String path) => [
    for (final part in path.split('/'))
      if (part.isNotEmpty && part != '.') part,
  ];
  final root = ledger.path.startsWith('/') ? '/' : '';
  final parts = partsOf(ledger.path);
  final tail = partsOf(earner.ledger ?? 'None');
  final cut = parts.length - tail.length;
  if (cut < 0 || (cut == 0 && root.isEmpty)) return null;
  for (var i = 0; i < tail.length; i++) {
    if (parts[cut + i] != tail[i]) return null;
  }
  return File('$root${[...parts.take(cut), guardLedger].join('/')}');
}

/// Which reviews pay.
extension ReviewReader on EarnedTime {
  /// The [rows] of the coach that pay in [window].
  ///
  /// A row pays if it is the first genuine review of its problem ever, and
  /// the guard's ledger holds a genuine accepted solution of that problem from
  /// the [acceptedLookbackDays] before the review ended. The row alone proves
  /// nothing. Null if the guard's ledger cannot be read; without a review in
  /// [window] it is not read at all.
  List<Row>? paidReviews(
    Earner earner,
    File ledger,
    List<int> key,
    List<Object?> rows,
    Window window,
  ) {
    final reviews = [
      for (final row in rows.whereType<Row>())
        if (row['kind'] == 'credit' &&
            _detail(row)['source'] == reviewSource &&
            rowIsGenuine(row, key))
          row,
    ];
    final landed = [
      for (final row in reviews)
        if (_review(row, window, log)) row,
    ];
    if (landed.isEmpty) return const [];
    final guard = guardLedgerFor(ledger, earner);
    if (guard == null) {
      log(
        '${earner.label} ledger ${ledger.path} is not at '
        'home/${earner.ledger}; cannot find the guard ledger',
      );
      return null;
    }
    final guardRows = readRows(guard, label: 'LeetCode', missingIsNo: false);
    if (guardRows == null) return null;
    final accepted = _accepted(guardRows, key);
    final firsts = _firsts(reviews);
    return [
      for (final row in landed)
        if (_paysFor(row, firsts, accepted)) row,
    ];
  }

  bool _paysFor(
    Row row,
    Map<String, Row> firsts,
    Map<String, List<double>> accepted,
  ) {
    final name = pythonJsonEncode(row['entry_id']);
    final slug = _slug(row);
    if (slug == null) {
      log('LeetCode review $name has no title_slug; it pays nothing');
      return false;
    }
    if (!identical(firsts[slug], row)) return false;
    final finished = pythonFloatOf(_detail(row)['finished_at']);
    if (finished == null) {
      log('LeetCode review $name has no usable finished_at; it pays nothing');
      return false;
    }
    final since = finished - acceptedLookbackDays * 24 * 60 * 60;
    return (accepted[slug] ?? const []).any(
      (time) => since <= time && time <= finished,
    );
  }
}

/// When each problem was solved, from the guard's genuine rows.
Map<String, List<double>> _accepted(List<Object?> rows, List<int> key) {
  final found = <String, List<double>>{};
  for (final row in rows.whereType<Row>()) {
    if (row['kind'] != 'credit' || !rowIsGenuine(row, key)) continue;
    final detail = _detail(row);
    if (isManual(row) || detail.containsKey('manual_grant')) continue;
    final slug = _slug(row);
    final stamp = pythonFloatOf(detail['submitted_at']);
    if (detail['source'] == 'leetcode' && slug != null && stamp != null) {
      found.putIfAbsent(slug, () => []).add(stamp);
    }
  }
  return found;
}

/// The earliest review of each problem; of two at one time, the first written.
Map<String, Row> _firsts(List<Row> rows) {
  double timeOf(Row row) {
    final stamp = pythonFloatOf(_detail(row)['finished_at']);
    if (stamp != null) return stamp;
    final written = pythonInstantOf(row['created_at']);
    return written == null ? double.infinity : secondsOf(written);
  }

  final firsts = <String, Row>{};
  for (final row in rows) {
    final slug = _slug(row);
    if (slug == null) continue;
    final before = firsts[slug];
    if (before == null || timeOf(row) < timeOf(before)) firsts[slug] = row;
  }
  return firsts;
}

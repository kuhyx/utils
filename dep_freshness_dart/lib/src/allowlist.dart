import 'dart:io';

import 'package:dep_freshness/src/cache.dart';
import 'package:dep_freshness/src/models.dart';
import 'package:python_compat/python_compat.dart';
import 'package:python_config/python_config.dart';

const String _file = 'dependency-freshness.allowlist.yaml';
const int _mostDays = 90;

/// The allowlist itself is wrong; the gate does not run against it.
class AllowlistError implements Exception {
  /// Creates the error.
  const AllowlistError(this.message);

  /// What is wrong, and in which entry.
  final String message;

  @override
  String toString() => message;
}

/// The allowlist of all repos, next to the gate.
///
/// The compiled gate lies in a cache folder, so its launcher says where.
PythonPath sharedAllowlist() {
  final own = Platform.environment['DEP_FRESHNESS_SHARED_ALLOWLIST'] ?? '';
  return own.isEmpty ? PythonPath(_file) : expandHome(own);
}

/// The holds for [root]: the shared ones, and its own, which win.
List<Hold> loadHolds(PythonPath root) => {
  for (final hold in _load(sharedAllowlist())) hold.label: hold,
  for (final hold in _load(root / _file)) hold.label: hold,
}.values.toList();

List<Hold> _load(PythonPath source) {
  if (!FileSystemEntity.isFileSync(source.text)) return const [];
  final Object? data;
  try {
    final text = pythonReadText(source.text);
    if (text == null) throw const FormatException('no UTF-8 text');
    data = pythonYamlDecode(text);
  } on FormatException catch (error) {
    throw AllowlistError('$source: unreadable (${error.message})');
  }
  if (data == null) return const [];
  if (data is! Map || !data.containsKey('exceptions')) {
    throw AllowlistError("$source: expected a top-level 'exceptions:' list");
  }
  final raw = data['exceptions'];
  if (!pythonTruthOf(raw)) return const [];
  if (raw is! List) {
    throw AllowlistError("$source: 'exceptions' must be a list");
  }
  final holds = [
    for (final (i, entry) in raw.indexed)
      _hold(entry, source, '$source: exceptions[$i]'),
  ];
  return holds..forEach(_checkDate);
}

Hold _hold(Object? raw, PythonPath source, String where) {
  if (raw is! Map) {
    throw AllowlistError('$where: each exception must be a mapping');
  }
  String field(String key) =>
      raw.containsKey(key) ? pythonStrip(pythonTextOf(raw[key])) : '';
  String? optional(String key) => pythonTruthOf(raw[key]) ? field(key) : null;
  final missing = const [
    'ecosystem',
    'package',
    'pinned',
    'reason',
    'blocked_by',
  ].where((key) => field(key).isEmpty);
  if (missing.isNotEmpty) {
    throw AllowlistError(
      '$where: missing required field(s): ${missing.join(', ')}',
    );
  }
  final hold = Hold(
    ecosystem: field('ecosystem'),
    package: field('package'),
    pinned: field('pinned'),
    reason: field('reason'),
    blockedBy: field('blocked_by'),
    latestKnown: optional('latest_known'),
    expires: optional('expires'),
    source: source,
  );
  final dated = hold.expires?.isNotEmpty ?? false;
  if (!hold.predicate) {
    if (dated) return hold;
    throw AllowlistError('$where: a discretionary entry requires expires');
  }
  if (dated) {
    throw AllowlistError(
      '$where: a predicate entry must NOT set expires -- it clears '
      'itself when the blocker lifts, and a date nobody can act on '
      'only turns the gate red for no actionable reason',
    );
  }
  if (hold.blocker case (
    final name,
    final version,
  ) when name.isEmpty || version.isEmpty) {
    throw AllowlistError(
      '$where: blocked_by must read transitive:<package>@<version>',
    );
  }
  if (hold.upstream && hold.upstreamRepo!.split('/').length != 2) {
    throw AllowlistError(
      '$where: blocked_by must read upstream:<owner>/<repo>',
    );
  }
  return hold;
}

final RegExp _date = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$');

/// The day in [text]; `2027-1-5` counts. Null when it is none.
Day? dayOf(String text) {
  final match = _date.firstMatch(text);
  if (match == null) return null;
  final (month, day) = (match[2]!.padLeft(2, '0'), match[3]!.padLeft(2, '0'));
  return Day.tryParse('${match[1]}-$month-$day');
}

void _checkDate(Hold hold) {
  final expires = hold.expires ?? '';
  if (hold.predicate || expires.isEmpty) return;
  final when = dayOf(expires);
  if (when == null) {
    throw AllowlistError(
      '${hold.source}: ${hold.package}: expires must be YYYY-MM-DD, '
      'got ${pythonReprOf(expires)}',
    );
  }
  final left = when.since(Day.of(DateTime.now()));
  if (left < 0) {
    throw AllowlistError('${hold.source}: ${hold.label} expired on $when');
  }
  if (left > _mostDays) {
    throw AllowlistError(
      '${hold.source}: ${hold.label} expires $when, '
      'more than $_mostDays days out',
    );
  }
}

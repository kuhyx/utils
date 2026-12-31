/// The rationed way out of a lock.
///
/// A few uses per week, month and quarter, then it is gone. Each use of the
/// last 30 days makes the wait longer, costs a written reason, and is signed.
library;

import 'dart:io';
import 'dart:math';

import 'package:gatelock/src/gate_log.dart';
import 'package:gatelock/src/log_integrity.dart';
import 'package:python_compat/python_compat.dart';

/// How hard one way out is to use.
class EscapePolicy {
  /// The limits that all lockers share, unless told otherwise.
  const new({
    required this.name,
    required this.label,
    this.perWeek = 1,
    this.perMonth = 3,
    this.perQuarter = 10,
    this.lockoutSeconds = 120,
    this.multiplier = 2,
    this.minChars = 120,
    this.reviewCount = 10,
  });

  /// The name in the written history.
  final String name;

  /// What one use is called for the user (`sick day`).
  final String label;

  /// Uses in 7 days.
  final int perWeek;

  /// Uses in 30 days.
  final int perMonth;

  /// Uses in 90 days.
  final int perQuarter;

  /// The wait before the first use.
  final int lockoutSeconds;

  /// How many times longer the wait gets for each use in 30 days.
  final int multiplier;

  /// How long the written reason must be.
  final int minChars;

  /// How many old reasons are shown again.
  final int reviewCount;
}

/// One use before it is accepted.
typedef EscapeDraft = ({
  String reason,
  String onset,
  int severity,
  String description,
});

/// The day of [moment] that a use counts for: all lockers use UTC here.
Day utcDay(DateTime moment) {
  final utc = moment.toUtc();
  return Day(utc.year, utc.month, utc.day);
}

/// The uses of one way out, in the file [path].
class EscapeTracker {
  /// Reads [path]. A missing or broken file has no uses.
  new(
    this.policy,
    this.path, {
    LogIntegrity? integrity,
    this.warn = warnOnStderr,
  }) : _integrity = integrity ?? LogIntegrity(warn: warn) {
    final raw = _read();
    if (raw == null) return;
    if (raw['used_days'] case final List<Object?> days) {
      usedDays.addAll(days.whereType<String>());
    }
    if (raw['justifications'] case final List<Object?> entries) {
      reasons.addAll(entries.whereType<Map<String, Object?>>());
    }
    for (final entry in reasons) {
      if (_integrity.verify(entry)) continue;
      // It still counts: else a key nobody can read would lift the limit.
      tampered++;
      warn(
        'escape history entry dated ${entry['date'] ?? '?'} failed its HMAC '
        'check: the file was edited, or the key cannot be read. It still '
        'counts.',
      );
    }
  }

  /// The limits.
  final EscapePolicy policy;

  /// The file.
  final String path;

  /// Where trouble is reported.
  final GateLog warn;

  final LogIntegrity _integrity;

  /// The days with a use, as `YYYY-MM-DD`.
  final List<String> usedDays = [];

  /// Every accepted use, as the file has it, the newest last.
  final List<Map<String, Object?>> reasons = [];

  /// How many of the entries read had no good signature.
  int tampered = 0;

  Map<String, Object?>? _read() {
    try {
      final raw = pythonJsonDecodeBytes(File(path).readAsBytesSync());
      return raw is Map<String, Object?> ? raw : null;
    } on PathNotFoundException {
      return null;
    } on Exception catch (error) {
      warn('could not read escape history $path: $error');
      return null;
    }
  }

  /// The uses in the [days] days up to [today].
  int count(int days, {required Day today}) {
    final before = today - days;
    var found = 0;
    for (final text in usedDays) {
      final day = _day(text);
      if (day == null) {
        warn('escape history has no day "$text"; it does not count');
      } else if (before < day && day <= today) {
        found++;
      }
    }
    return found;
  }

  /// `strptime` also reads a month or a day without its zero, and one space
  /// before such a day.
  static Day? _day(String text) {
    final parts = _loose.firstMatch(text);
    if (parts == null) return null;
    String two(int part) => parts[part]!.trimLeft().padLeft(2, '0');
    return Day.tryParse('${parts[1]}-${two(2)}-${two(3)}');
  }

  static final _loose = RegExp(r'^(\d{4})-(\d\d?)-(\d\d?| \d)$');

  /// Whether a limit is reached: then the way out is not even shown.
  bool exhausted({required Day today}) =>
      count(7, today: today) >= policy.perWeek ||
      count(30, today: today) >= policy.perMonth ||
      count(90, today: today) >= policy.perQuarter;

  /// The wait before the next use.
  int waitSeconds({required Day today}) {
    // An edited file can hold any number of uses; the wait must not overflow.
    const most = 1 << 50;
    var wait = policy.lockoutSeconds;
    for (var i = count(30, today: today); i > 0 && wait < most; i--) {
      wait *= policy.multiplier;
      if (policy.multiplier <= 1) break;
    }
    return wait;
  }

  /// What is used of the budget, on one line.
  String budgetSummary({required Day today}) {
    final EscapePolicy(:label, :perWeek, :perMonth, :perQuarter) = policy;
    int used(int days) => count(days, today: today);
    return '$label: ${used(7)}/${perWeek}w · ${used(30)}/${perMonth}m · '
        '${used(90)}/${perQuarter}q';
  }

  /// What is wrong with [draft], for the user; null when it is good.
  String? complaint(EscapeDraft draft) {
    if (pythonStrip(draft.reason).isEmpty) return 'Say what the problem is.';
    if (pythonStrip(draft.onset).isEmpty) return 'Say when it started.';
    if (draft.severity < 1 || draft.severity > 10) {
      return 'Severity must be between 1 and 10.';
    }
    final written = pythonStrip(draft.description).runes.length;
    return written < policy.minChars
        ? 'Explain properly: $written/${policy.minChars} characters.'
        : null;
  }

  /// Signs [draft] and writes it down as a use on [today]; false when the file
  /// cannot be written.
  bool record(EscapeDraft draft, {required Day today}) {
    final entry = <String, Object?>{
      'date': '$today',
      'policy': policy.name,
      'reason': pythonStrip(draft.reason),
      'onset': pythonStrip(draft.onset),
      'severity': draft.severity,
      'description': pythonStrip(draft.description),
    };
    if (_integrity.sign(entry) case final hmac?) entry['hmac'] = hmac;
    reasons.add(entry);
    if (!usedDays.contains('$today')) usedDays.add('$today');
    final text = pythonJsonEncode({
      'used_days': usedDays,
      'justifications': reasons,
    }, indent: 2);
    // Beside it and then renamed: a crash half way must not empty the history,
    // since an empty one is a full budget. A write over an old file does not
    // wait for the disk: on a full PC that stopped the window for seconds, and
    // ext4 writes the data before the rename anyway.
    final fresh = File('$path.$pid.tmp');
    try {
      fresh.parent.createSync(recursive: true);
      fresh
        ..writeAsStringSync(text, flush: !File(path).existsSync())
        ..renameSync(path);
    } on FileSystemException catch (error) {
      warn('could not save escape history $path: $error');
      return false;
    }
    return true;
  }

  /// The last uses, the newest last.
  List<Map<String, Object?>> get recent =>
      reasons.sublist(max(0, reasons.length - policy.reviewCount));

  /// The last uses as a text: his own old words are half of what deters.
  String formatRecent() {
    if (recent.isEmpty) return '(no previous uses)';
    return recent.map(_line).join('\n');
  }

  static String _line(Map<String, Object?> entry) {
    String part(String key, [String missing = '?']) =>
        entry.containsKey(key) ? pythonStrOf(entry[key]) : missing;
    final start = String.fromCharCodes(part('description', '').runes.take(120));
    return '${part('date')}  [${part('severity')}/10] '
        '${part('reason', '')}: $start';
  }
}

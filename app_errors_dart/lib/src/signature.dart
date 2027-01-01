import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:python_compat/python_compat.dart';

/// The longest normalised message kept in a signature, in characters.
const int maxMessage = 160;

/// The entry kind of a wait over a second that the user saw.
const String slowKind = 'perf.slow';

/// The entry kind of a freeze that was the PC's, not the app's.
const String overloadKind = 'pc.overload';

/// The one id of [overloadKind] per app: the board adds them up in one ticket.
const String overloadId = 'pc-overloaded';

final RegExp _type = pythonRegExp(
  r'(?:Unhandled error: )?([A-Z][\w$]*(?:Exception|Error))\b',
);

/// Dart errors whose text does not name their type.
const Map<String, String> _dartPrefixes = {
  'Bad state': 'StateError',
  'Invalid argument': 'ArgumentError',
  'Unsupported operation': 'UnsupportedError',
  'Null check operator': 'TypeError',
  'Concurrent modification': 'ConcurrentModificationError',
};

/// What changes from report to report, and the mask of each, in this order.
final List<(RegExp, String)> _volatile = [
  (pythonRegExp(r'(https?://\S+|<url>)'), '<url>'),
  (
    pythonRegExp(
      r'\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\b',
      ignoreCase: true,
    ),
    '<uuid>',
  ),
  (pythonRegExp(r'\b(?=[0-9a-f]*\d)[0-9a-f]{8,}\b', ignoreCase: true), '<hex>'),
  (pythonRegExp(r'\b\d+(\.\d+)?\b'), '<n>'),
  (pythonRegExp(r'\s+'), ' '),
];
final RegExp _frame = pythonRegExp(r'#\d+\s+');
final RegExp _lineAndColumn = pythonRegExp(r'(\.(?:dart|py|gd))(:\d+)+');

/// Frames of the reporting itself, never the place of the bug.
const List<String> _plumbing = [
  'package:kartka/app/error_hooks.dart',
  'package:kartka/core/diagnostics/',
  'package:crdt_sync_flutter/src/errors/',
  'gatelock/error_report.py',
  'res://addons/app_errors/',
];

/// What groups the reports of one bug.
///
/// The type of the error, its message without what changes each time, and the
/// place: the first frame of the app without line numbers, else the route,
/// else the kind. A slow wait is its route and operation, never its time.
/// Tickets carry the [id], so it must not change.
class Signature {
  const Signature._(this.id, this.type, this.message, this.where);

  /// The signature of one report of [app].
  factory Signature.of(Map<String, Object?> entry, {required String app}) {
    final kind = entry.containsKey('kind') ? pythonStrOf(entry['kind']) : '?';
    final route = entry['route'];
    if (kind == slowKind) {
      final operation = _orUnknown(entry['operation']);
      return Signature._hashed(
        slowKind,
        'slow wait: $operation',
        'route ${_orUnknown(route)}',
        hashed: (type, _, where) => '$type|$where|$operation',
      );
    }
    final error = entry.containsKey('error') ? pythonStrOf(entry['error']) : '';
    final message = normalise(error);
    if (kind == overloadKind) {
      return Signature._(overloadId, kind, message, 'kind $kind');
    }
    return Signature._hashed(
      errorType(error, kind),
      message,
      topFrame(textsOf(entry['stack']), markOf(entry, app)) ??
          (pythonTruthOf(route) ? 'route ${pythonStrOf(route)}' : 'kind $kind'),
    );
  }

  factory Signature._hashed(
    String type,
    String message,
    String where, {
    String Function(String type, String message, String where) hashed = _joined,
  }) => Signature._(
    hexDigest(hashed(type, message, where), 10),
    type,
    message,
    where,
  );

  /// The id of the group.
  final String id;

  /// The type of the error, else the kind of the report.
  final String type;

  /// The message with what changes masked.
  final String message;

  /// The place.
  final String where;
}

String _joined(String type, String message, String where) =>
    '$type|$message|$where';

String _orUnknown(Object? value) =>
    pythonTruthOf(value) ? pythonStrOf(value) : '?';

/// The first [length] signs of the SHA-1 of [text]: a key, not security.
String hexDigest(String text, int length) =>
    sha1.convert(utf8.encode(text)).toString().substring(0, length);

/// The type of exception that [error] names, else [kind].
String errorType(String error, String kind) {
  if (_type.matchAsPrefix(error) case final match?) return match[1]!;
  for (final MapEntry(key: prefix, value: name) in _dartPrefixes.entries) {
    if (error.startsWith(prefix)) return name;
  }
  return kind;
}

/// [message] with links, ids and numbers masked, cut to [maxMessage].
String normalise(String message) {
  var text = message;
  for (final (pattern, mask) in _volatile) {
    text = text.replaceAll(pattern, mask);
  }
  return String.fromCharCodes(pythonStrip(text).runes.take(maxMessage));
}

/// The first frame with [mark] in it that is not of the reporting itself.
String? topFrame(List<String> stack, String mark) {
  for (final frame in stack) {
    if (!frame.contains(mark) || _plumbing.any(frame.contains)) continue;
    final text = pythonStrip(frame);
    return text
        .substring(_frame.matchAsPrefix(text)?.end ?? 0)
        .replaceAllMapped(_lineAndColumn, (match) => match[1]!);
  }
  return null;
}

/// What marks the app's own frames in [entry].
String markOf(Map<String, Object?> entry, String app) =>
    switch (entry['mark']) {
      final String mark when mark.isNotEmpty => mark,
      _ => 'package:$app/',
    };

/// The items of a list as texts; none when [value] is no list.
List<String> textsOf(Object? value) => [
  if (value is List<Object?>) ...value.map(pythonStrOf),
];

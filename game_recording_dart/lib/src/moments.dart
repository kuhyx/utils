import 'package:game_recording/src/config.dart';
import 'package:python_compat/python_compat.dart';

/// Fields that every entry has; a moment as it is leaves them out.
const Set<String> _envelope = {
  'session', 'time', 'frame', 'tag', 'event', 'seq', 'ms', //
};

/// The name of the event of [row], or nothing.
String eventName(Row row) =>
    row.containsKey('event') ? pythonStrOf(row['event']) : '';

/// A moment at the game clock of [row]; the rules of a game build theirs with
/// this. A field in [extra] never replaces the kind or the label.
Moment moment(
  Row row,
  String kind,
  String label, [
  Map<String, Object?> extra = const {},
]) => {
  'kind': kind,
  'label': label,
  'event': eventName(row),
  'seq': row['seq'],
  'ms': row['ms'],
  if (pythonTruthOf(row['game'])) 'game': row['game'],
  for (final MapEntry(:key, :value) in extra.entries)
    if (key != 'kind' && key != 'label') key: value,
};

/// The number in field [key]; a [FormatException] when there is none.
num numberOf(Row row, String key) => switch (row[key]) {
  final num value => value,
  _ => throw FormatException('an entry has no number $key'),
};

Map<String, Object?> _keep(Row row, List<String> keys) => {
  for (final key in keys)
    if (row.containsKey(key)) key: row[key],
};

/// The text of field [key]; nothing when it is not there.
String _text(Row row, String key) =>
    row.containsKey(key) ? pythonStrOf(row[key]) : '';

/// A value as text for a label: a list reads `a,b,c`.
String _words(Object? value) =>
    value is List ? value.map(pythonStrOf).join(',') : pythonStrOf(value);

Moment? _direct(Row row, MomentMap map) {
  final name = eventName(row);
  final fields = map.direct[name];
  if (fields == null) return null;
  final extra = _keep(row, fields);
  final detail = [
    for (final value in extra.values)
      if (value != null && value != '') _words(value),
  ].join(' ');
  final label = '$name ${_text(row, 'game')} $detail'.replaceAll('  ', ' ');
  return moment(row, name, pythonStrip(label), extra);
}

Moment? _gameEnd(Row row, MomentMap map) => eventName(row) != 'game_end'
    ? null
    : moment(
        row,
        'game_end',
        pythonStrip('game_end ${_text(row, 'outcome')}'),
        _keep(row, map.gameEndFields),
      );

Moment? _annotation(Row row, MomentMap map) => eventName(row) != 'annotation'
    ? null
    : moment(row, 'annotation', 'F12 annotation', {
        'png': row.containsKey('image') ? row['image'] : '',
        'marks': row['marks'],
      });

Moment? _engineError(Row row, MomentMap map) {
  final kind = row['kind'];
  if (eventName(row) != 'engine_error' || !map.errorKinds.contains(kind)) {
    return null;
  }
  final text = String.fromCharCodes(_text(row, 'message').runes.take(60));
  return moment(row, 'engine_error', 'engine_error $text', {
    'error_kind': kind,
    ..._keep(row, const ['message', 'file', 'line']),
  });
}

Moment? _asItIs(Row row, MomentMap map) {
  final name = eventName(row);
  if (!map.passthroughPrefixes.any(name.startsWith)) return null;
  return moment(row, name, name, {
    for (final MapEntry(:key, :value) in row.entries)
      if (!_envelope.contains(key)) key: value,
  });
}

Moment? _one(Row row, MomentMap map) {
  for (final classifier in map.classifiers) {
    if (classifier(row) case final Moment found) return found;
  }
  return _direct(row, map) ??
      _gameEnd(row, map) ??
      _annotation(row, map) ??
      _engineError(row, map) ??
      _asItIs(row, map);
}

/// The moments that one entry makes.
List<Moment> classify(List<Row> rows, MomentMap map) => [
  for (final row in rows) ?_one(row, map),
];

/// The moments that need more than one entry.
List<Moment> derive(List<Row> rows, MomentMap map) => [
  ..._hitches(rows, map.hitchMergeSeconds),
  for (final rule in map.sessionRules) ...rule(rows),
];

/// A burst of `hitch` entries that are closer than [mergeSeconds] is one
/// moment.
List<Moment> _hitches(List<Row> rows, double mergeSeconds) {
  final found = <Moment>[];
  num last = 0;
  for (final row in rows) {
    if (eventName(row) != 'hitch') continue;
    final long = row.containsKey('dur_ms') ? numberOf(row, 'dur_ms') : 0;
    final now = numberOf(row, 'ms');
    if (found.isNotEmpty && now - last <= mergeSeconds * 1000) {
      final burst = found.last;
      burst['count'] = (burst['count']! as int) + 1;
      if (long > (burst['max_ms']! as num)) burst['max_ms'] = long;
    } else {
      found.add(
        moment(row, 'hitch', '', {
          'count': 1,
          'max_ms': long,
          'cause': row.containsKey('cause') ? row['cause'] : '',
          'derived': true,
        }),
      );
    }
    found.last['label'] =
        'hitch x${found.last['count']} max ${pythonStrOf(found.last['max_ms'])}'
        ' ms';
    last = now;
  }
  return found;
}

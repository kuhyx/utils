import 'package:game_recording/src/config.dart';
import 'package:game_recording/src/moments.dart';
import 'package:python_compat/python_compat.dart';

// The entries of the game have `ms` since its log opened. One `recording_sync`
// entry has an `ms` and the unix time of the same instant, and the recorder
// starts at the unix time t0, so
//
//     t = sync.unix + (entry.ms - sync.ms) / 1000 - t0
//
// is the second on the timeline of the file: what mpv shows with
// `--rebase-start-time=no`, and where the chapters are. When the window of the
// game goes away and comes back there is one file for each run, all on the same
// timeline.

/// One file of a recording: where it starts on the timeline and how long it is.
typedef Part = ({String file, double start, double duration});

/// One instant on the clock of the game and on that of the wall.
typedef Sync = ({double unix, int ms, String method, bool approx});

/// The entries of [session] in the file [path]; broken lines do not count.
List<Row> loadSession(String path, String session) {
  final text = pythonReadText(path);
  if (text == null) throw FormatException('cannot read $path');
  final rows = <Row>[];
  for (final line in pythonSplitLines(text)) {
    try {
      final row = pythonJsonDecode(line);
      if (row is Row && row['session'] == session) rows.add(row);
    } on FormatException {
      continue;
    }
  }
  return rows;
}

/// The exact pair of `recording_sync`, else the `time` of `session_start`, in
/// whole seconds.
Sync findSync(List<Row> rows) {
  for (final row in rows) {
    if (row['event'] != 'recording_sync') continue;
    final micros = row.containsKey('unix_us');
    if (!micros && !row.containsKey('unix')) continue;
    final unix = micros
        ? numberOf(row, 'unix_us') / 1000000
        : pythonFloatOf(row['unix']);
    if (unix == null) throw const FormatException('unix is no number');
    final ms = numberOf(row, 'ms').truncate();
    return (unix: unix, ms: ms, method: 'recording_sync', approx: false);
  }
  for (final row in rows) {
    if (row['event'] != 'session_start' || !row.containsKey('time')) continue;
    final time = row['time'];
    final wall = time is String ? pythonInstantOf(time) : null;
    if (wall == null) throw const FormatException('session_start: odd time');
    final ms = row.containsKey('ms') ? numberOf(row, 'ms').truncate() : 0;
    const method = 'session_start.time';
    return (unix: secondsOf(wall), ms: ms, method: method, approx: true);
  }
  throw const FormatException('no recording_sync or session_start entry');
}

/// Names the file in which the moment is, or says why it is in none.
void _place(Moment moment, double t, List<Part> parts) {
  for (final part in parts) {
    if (part.start - 1e-6 <= t && t <= part.start + part.duration + 1e-6) {
      if (part.file.isNotEmpty) moment['file'] = part.file;
      return;
    }
  }
  final String where;
  if (t < parts.first.start) {
    where = 'before_recording';
  } else if (t > parts.last.start + parts.last.duration) {
    where = 'after_recording';
  } else {
    where = 'in_gap';
  }
  moment[where] = true;
}

int _order(num a, num b) => a < b ? -1 : (a > b ? 1 : 0);

num _sequence(Moment moment) =>
    pythonTruthOf(moment['seq']) ? numberOf(moment, 'seq') : 0;

/// The document `events.json` of one recording that starts at [t0].
Map<String, Object?> buildEvents(
  List<Row> entries, {
  required String session,
  required double t0,
  required List<Part> parts,
  required MomentMap map,
}) {
  final rows = [
    for (final row in entries)
      if (row['session'] == session) row,
  ];
  final sync = findSync(rows);
  if (parts.isEmpty) throw const FormatException('no file was recorded');
  final events = [...classify(rows, map), ...derive(rows, map)];
  for (final moment in events) {
    final t = sync.unix + (numberOf(moment, 'ms') - sync.ms) / 1000 - t0;
    moment['t'] = double.parse(pythonFixed(t, 6));
    _place(moment, t, parts);
  }
  final tagged = rows.where((row) => row.containsKey('tag')).firstOrNull;
  // The sort of Dart may swap equals, so the place in the list decides then.
  final order = [for (var i = 0; i < events.length; i++) i]
    ..sort((a, b) {
      final (one, two) = (events[a], events[b]);
      var found = _order(one['t']! as double, two['t']! as double);
      if (found == 0) found = _order(_sequence(one), _sequence(two));
      return found == 0 ? a - b : found;
    });
  final (first, last) = (
    parts.first.start,
    parts.last.start + parts.last.duration,
  );
  return {
    'session': session,
    'tag': tagged == null ? '' : tagged['tag'],
    't0_unix': t0,
    'video': <String, Object?>{
      'start_s': first,
      'duration_s': last - first,
      'end_s': last,
      'parts': [
        for (final part in parts)
          {
            'file': part.file,
            'start_s': part.start,
            'duration_s': part.duration,
          },
      ],
    },
    'sync': {
      'method': sync.method,
      'approx': sync.approx,
      'unix': sync.unix,
      'ms': sync.ms,
    },
    'events': [for (final at in order) events[at]],
  };
}

/// Whether a file shows the moment: it is not before, after or between them.
bool inRecording(Moment moment) => !const [
  'before_recording',
  'after_recording',
  'in_gap',
].any((where) => pythonTruthOf(moment[where]));

/// [text] as ffmetadata wants it.
String escapeMeta(String text) =>
    text.replaceAllMapped(RegExp(r'[=;#\\\n]'), (match) => '\\${match[0]}');

/// The milliseconds of [seconds], a half to the even number as in Python.
int millisOf(double seconds) => int.parse(pythonFixed(seconds * 1000, 0));

/// The chapters of [part] as an ffmetadata file, one for each moment in it;
/// null when it has none.
///
/// ffmpeg drops a second chapter at the same start, so moments of the same
/// millisecond share one.
String? chaptersOf(List<Moment> events, Part part) {
  final titles = <int, List<String>>{};
  for (final event in events) {
    if (!inRecording(event)) continue;
    if (event.containsKey('file') && event['file'] != part.file) continue;
    titles
        .putIfAbsent(millisOf(event['t']! as double), () => [])
        .add(pythonStrOf(event['label']));
  }
  if (titles.isEmpty) return null;
  final starts = titles.keys.toList();
  final out = StringBuffer(';FFMETADATA1\n');
  for (final (i, start) in starts.indexed) {
    final next = i + 1 < starts.length
        ? starts[i + 1] - 1
        : millisOf(part.start + part.duration);
    out
      ..writeln('[CHAPTER]')
      ..writeln('TIMEBASE=1/1000')
      ..writeln('START=$start')
      ..writeln('END=${next < start ? start : next}')
      ..writeln('title=${escapeMeta(titles[start]!.join(' | '))}');
  }
  return '$out';
}

import 'dart:io';

import 'package:game_recording/src/config.dart';
import 'package:game_recording/src/timeline.dart';
import 'package:python_compat/python_compat.dart';

/// One `events.json`.
typedef Document = Map<String, Object?>;

/// mpv starts so many seconds before the moment, to show what led to it.
const double _lead = 3;

/// The folder has no recording, or the recording no such moment.
class NotThere implements Exception {
  /// Creates the error.
  const NotThere(this.message);

  /// What is not there.
  final String message;
}

/// [seconds] on the timeline as `mm:ss.mmm`.
String stamp(double seconds) {
  final millis = millisOf(seconds.abs());
  String two(int value) => '$value'.padLeft(2, '0');
  return '${seconds < 0 ? '-' : ''}${two(millis ~/ 60000)}:'
      '${two(millis ~/ 1000 % 60)}.${'${millis % 1000}'.padLeft(3, '0')}';
}

/// The `events.json` files of [folder], the newest first.
List<File> recordings(String folder) {
  final from = Directory(folder);
  if (!from.existsSync()) return const [];
  final found =
      [
        for (final file in from.listSync())
          if (file.path.endsWith('.events.json'))
            (file: File(file.path), changed: file.statSync().modified),
      ]..sort((a, b) {
        final order = b.changed.compareTo(a.changed);
        // The name starts with the time of the session.
        return order != 0 ? order : b.file.path.compareTo(a.file.path);
      });
  return [for (final (:file, changed: _) in found) file];
}

/// Reads one `events.json`.
Document readDocument(File file) =>
    switch (pythonJsonDecode(pythonReadText(file.path) ?? '')) {
      final Document document => document,
      _ => throw const FormatException('not an object'),
    };

/// The newest recording in [folder], of a session that starts with [session].
Document newest(String folder, String session) {
  final found = recordings(
    folder,
  ).where((file) => PythonPath(file.path).name.startsWith(session));
  if (found.isEmpty) throw NotThere('no recordings in $folder');
  return readDocument(found.first);
}

double _number(Object? from, String key) =>
    switch (from is Map ? from[key] : null) {
      final num value => value.toDouble(),
      _ => throw FormatException('no number $key'),
    };

Map<String, Object?> _video(Document document) => switch (document['video']) {
  final Map<String, Object?> video => video,
  _ => throw const FormatException('no video'),
};

List<Part> _partsOf(Map<String, Object?> video) => [
  if (video['parts'] case final List<Object?> parts)
    for (final part in parts)
      if (part is Map<String, Object?>)
        (
          file: pythonStrOf(part['file']),
          start: _number(part, 'start_s'),
          duration: _number(part, 'duration_s'),
        ),
];

String _orNothing(Map<String, Object?> from, String key) =>
    from.containsKey(key) ? pythonStrOf(from[key]) : '';

/// The moments that a file shows, in the order of their numbers from 1.
List<Moment> shownMoments(Document document) => [
  if (document['events'] case final List<Object?> events)
    for (final event in events)
      if (event is Moment && inRecording(event)) event,
];

/// One recording as text: a line for itself, notes, and its moments.
String table(Document document) {
  final video = _video(document);
  final parts = _partsOf(video);
  final sync = document['sync'];
  final own = _orNothing(video, 'file');
  final spans = [
    for (final (:file, :start, :duration) in parts)
      '$file ${stamp(start)}-${stamp(start + duration)}',
  ].join(', ');
  const rough =
      'note: clocks synced from a whole-second wall time '
      '(build without recording_sync), +-1 s';
  final session = pythonStrOf(document['session']);
  final length = stamp(_number(video, 'duration_s'));
  final lines = [
    '$session  ${_orNothing(document, 'tag')}  $length  $own',
    if (parts.length > 1)
      'note: the window went away; ${parts.length} parts: $spans',
    if (sync is Map<String, Object?> && pythonTruthOf(sync['approx'])) rough,
    for (final (i, event) in shownMoments(document).indexed)
      [
        '${i + 1}'.padLeft(3),
        stamp(_number(event, 't')),
        pythonStrOf(event['label']),
        if (pythonTruthOf(event['png'])) pythonStrOf(event['png']),
        if (pythonTruthOf(event['file']) && event['file'] != video['file'])
          '[${event['file']}]',
      ].join('  '),
  ];
  return lines.join('\n');
}

/// One line for each recording in [folder], the newest first.
String listing(String folder) => recordings(folder)
    .map(readDocument)
    .map(
      (document) =>
          '${pythonStrOf(document['session'])}  '
          '${stamp(_number(_video(document), 'duration_s'))}  '
          '${shownMoments(document).length} moments  '
          '${_orNothing(document, 'tag')}',
    )
    .join('\n');

/// The command that plays the recording at moment [number], or from its start.
/// `--rebase-start-time=no` keeps mpv on the timeline of the file.
List<String> openCommand(Document document, String folder, int? number) {
  final video = _video(document);
  final parts = _partsOf(video);
  var file = _orNothing(video, 'file');
  var first = parts.isEmpty ? _number(video, 'start_s') : parts.first.start;
  final command = ['mpv', '--rebase-start-time=no', '--force-window=yes'];
  if (number != null) {
    final moments = shownMoments(document);
    if (number < 1 || number > moments.length) {
      throw NotThere('no moment $number (1..${moments.length})');
    }
    final moment = moments[number - 1];
    if (moment.containsKey('file')) file = pythonStrOf(moment['file']);
    first =
        parts.where((part) => part.file == file).firstOrNull?.start ?? first;
    final at = _number(moment, 't') - _lead;
    command.add('--start=${pythonFixed(at > first ? at : first, 3)}');
  }
  return [...command, (PythonPath(folder) / file).text];
}

/// [words] as a line for the shell.
String shellLine(List<String> words) => [
  for (final word in words)
    if (RegExp(r'^[a-zA-Z0-9@%+=:,./_-]+$').hasMatch(word))
      word
    else
      "'${word.replaceAll("'", "'\"'\"'")}'",
].join(' ');

import 'dart:io';
import 'dart:math';

import 'package:game_recording/src/config.dart';
import 'package:game_recording/src/gsr.dart';
import 'package:game_recording/src/procs.dart';
import 'package:game_recording/src/timeline.dart';
import 'package:python_compat/python_compat.dart';

/// A file ends where its last packet ends, which is in its last seconds.
const double _tailSeconds = 5;

Object? _field(Object? from, String key) =>
    from is Map<String, Object?> ? from[key] : null;

double? _seconds(Object? from, String key) => switch (_field(from, key)) {
  null => null,
  final value =>
    pythonFloatOf(value) ?? (throw FormatException('odd $key: $value')),
};

Future<Object?> _probe(String video, List<String> words) async =>
    pythonJsonDecode(
      await outputOf([
        ...['ffprobe', '-v', 'error', '-of', 'json'],
        ...[...words, video],
      ], limit: const Duration(minutes: 1)),
    );

/// Where [video] starts on its timeline, and how long it is.
///
/// Not the duration that the file tells: programs do not agree whether that
/// counts from zero or from the first stamp.
Future<({double start, double duration})> probeSpan(String video) async {
  const facts = ['-show_entries', 'format=start_time,duration'];
  final format = _field(await _probe(video, facts), 'format');
  final start = _seconds(format, 'start_time') ?? 0;
  final told = _seconds(format, 'duration');
  final answer = await _probe(video, [
    // A finished file has an index, so ffprobe can jump to the end.
    if (told != null) ...[
      '-read_intervals',
      '${pythonFloat(max(0, told - _tailSeconds))}%',
    ],
    ...['-show_entries', 'packet=pts_time,duration_time'],
  ]);
  final packets = _field(answer, 'packets');
  if (packets is! List) throw FormatException('no packets in $video');
  double? end;
  for (final packet in packets) {
    final at = _seconds(packet, 'pts_time');
    if (at == null) continue;
    final last = at + (_seconds(packet, 'duration_time') ?? 0);
    if (end == null || last > end) end = last;
  }
  return (start: start, duration: max<double>(0, (end ?? start) - start));
}

/// Copies [video] with the chapters of the file [chapters] in it. Every stamp
/// stays (`-copyts`), so the times of the moments stay right.
Future<void> _embed(String video, String chapters) async {
  final made = besideVideo(video, '.chapters.mkv');
  await outputOf([
    ...['ffmpeg', '-v', 'error', '-y', '-copyts', '-i', video],
    ...['-f', 'ffmetadata', '-i', chapters, '-map', '0', '-map_metadata', '0'],
    ...['-map_chapters', '1', '-c', 'copy', '-f', 'matroska', made],
  ], limit: const Duration(minutes: 5));
  File(made).renameSync(video);
}

/// The files of the recording that are there, each on the timeline.
Future<List<Part>> _parts(
  PythonPath folder,
  Map<String, Object?> meta,
  double t0,
) async {
  final listed = meta['parts'];
  final names = [
    for (final name
        in listed is List && listed.isNotEmpty ? listed : [meta['video']])
      if (File((folder / '$name').text).existsSync()) '$name',
  ];
  final firsts = meta['first_frame_unix'];
  if (firsts is Map<String, Object?>) {
    for (final name in firsts.keys.where(names.contains)) {
      await alignPart(
        (folder / name).text,
        first: _seconds(firsts, name)!,
        t0: t0,
      );
    }
  }
  final parts = <Part>[];
  for (final name in names) {
    final (:start, :duration) = await probeSpan((folder / name).text);
    parts.add((file: name, start: start, duration: duration));
  }
  return parts;
}

/// Makes `<session>.events.json` and the chapters of each file from
/// `<session>.rec.json`, and returns the document.
///
/// Throws a [FormatException], a [ProgramError] or a [FileSystemException].
Future<Map<String, Object?>> finalize(String path, MomentMap map) async {
  final file = PythonPath(path);
  final meta = pythonJsonDecode(
    pythonReadText(file.text) ??
        (throw FormatException('cannot read ${file.text}')),
  );
  final t0 = _seconds(meta, 't0_unix');
  final session = _field(meta, 'session');
  final feedback = _field(meta, 'feedback');
  if (meta is! Map<String, Object?> ||
      t0 == null ||
      session is! String ||
      feedback is! String) {
    throw FormatException('${file.text} tells of no recording');
  }
  final folder = file.parent;
  final parts = await _parts(folder, meta, t0);
  final document = buildEvents(
    loadSession(feedback, session),
    session: session,
    t0: t0,
    parts: parts,
    map: map,
  );
  (document['video']! as Map<String, Object?>)
    ..['file'] = parts.first.file
    ..['encoder'] = meta.containsKey('encoder') ? meta['encoder'] : '';
  final chapters = File((folder / '$session.ffmeta').text);
  try {
    for (final part in parts) {
      final text = chaptersOf(document['events']! as List<Moment>, part);
      if (text == null) continue;
      chapters.writeAsStringSync(text);
      await _embed((folder / part.file).text, chapters.path);
    }
  } finally {
    if (chapters.existsSync()) chapters.deleteSync();
  }
  File(
    (folder / '$session.events.json').text,
  ).writeAsStringSync('${pythonJsonEncode(document, indent: 1)}\n');
  return document;
}

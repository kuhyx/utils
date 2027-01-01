import 'dart:io';

import 'package:feedback_inbox/src/bundle.dart';
import 'package:python_compat/python_compat.dart';

const int _titleCap = 120;
const String _corruptTag = ' [corrupt report.json]';
const String _corruptLine =
    'Warning: report.json is corrupt; the note below comes from the entry.';

final RegExp _section = pythonRegExp('^(?=## )', multiLine: true);
final RegExp _heading = pythonRegExp(r'^##(?=\s)', multiLine: true);
final RegExp _bodyEnd = pythonRegExp('^- Screenshot', multiLine: true);
final RegExp _game = RegExp('Game `([^`]*)`, combo `([^`]*)`');

/// What the inbox needs of a `report.json`.
typedef Report = ({String note, String game, String combo});

/// The task to make.
typedef TaskDraft = ({String title, String body, String due});

/// The report in [file]; null if it is no JSON object.
Report? readReport(File file) {
  final text = pythonReadText(file.path);
  if (text == null) return null;
  try {
    final data = pythonJsonDecode(text);
    if (data is! Map) return null;
    String field(String name) => switch (data[name]) {
      final String text => text,
      _ => '',
    };
    return (note: field('note'), game: field('game'), combo: field('combo'));
  } on FormatException {
    return null;
  }
}

/// The section about [bundle] in a `feedback-<date>.md` of [feedback].
///
/// It is found by the folder in its paths. The time in its heading has no
/// milliseconds, so it could be that of the bundle next to it.
String? findEntry(Directory feedback, Directory bundle) {
  final files = [
    for (final entity in feedback.listSync())
      if (nameOf(entity) case final name
          when name.startsWith('feedback-') && name.endsWith('.md'))
        entity.path,
  ]..sort(compareByCodePoint);
  for (final file in files) {
    final sections = pythonReadText(file)?.split(_section) ?? const <String>[];
    for (final section in sections) {
      if (section.contains('/${nameOf(bundle)}/')) return pythonStrip(section);
    }
  }
  return null;
}

/// His note in [entry]: between the heading and the list of files.
String _noteIn(String entry) {
  final heading = entry.indexOf('\n');
  final rest = heading < 0 ? '' : entry.substring(heading + 1);
  return pythonStrip(rest.substring(0, _bodyEnd.firstMatch(rest)?.start));
}

/// The first [count] characters of [text].
String headOf(String text, int count) =>
    String.fromCharCodes(text.runes.take(count));

String _firstLine(String note) {
  final line = pythonSplitLines(
    note,
  ).map(pythonStrip).firstWhere((line) => line.isNotEmpty, orElse: () => '');
  return line.runes.length > _titleCap
      ? '${headOf(line, _titleCap - 1)}…'
      : line;
}

/// The task for the bundle [stamp] of [repo]: its [entry] and its [report],
/// which is null if it is corrupt.
TaskDraft buildTask(String repo, String stamp, String entry, Report? report) {
  final found = _game.firstMatch(entry);
  String either(String? reported, int group) =>
      reported == null || reported.isEmpty ? (found?[group] ?? '') : reported;

  final saved = savedAt(stamp).toIso8601String();
  final due = dueAt(savedAt(stamp)).toIso8601String();
  final line = _firstLine(report?.note ?? _noteIn(entry));
  final name = line.isNotEmpty
      ? line
      : [
          either(report?.game, 1),
          either(report?.combo, 2),
          saved.substring(11, 16),
        ].where((part) => part.isNotEmpty).join(' ');
  return (
    title: '$repo feedback: $name${report == null ? _corruptTag : ''}',
    body: [
      'Due: ${due.substring(0, 16).replaceFirst('T', ' ')}',
      '',
      if (report == null) ...[_corruptLine, ''],
      // The todo app starts a part of a note at every `## `: none may be here.
      entry.replaceAll(_heading, '###'),
    ].join('\n'),
    due: due.substring(0, 19),
  );
}

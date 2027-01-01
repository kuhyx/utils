import 'dart:convert';
import 'dart:io';

import 'package:focus_project/src/files.dart';
import 'package:focus_project/src/json.dart';
import 'package:focus_project/src/projects.dart';
import 'package:focus_project/src/wall_time.dart';
import 'package:python_compat/python_compat.dart';

/// One thing that was shown or said about a milestone.
class Evidence {
  /// A row of the file.
  const Evidence({
    required this.ms,
    required this.milestone,
    required this.kind,
    required this.value,
  });

  /// When it was recorded, in unix milliseconds.
  final int ms;

  /// The id of the milestone, or `phone` for a report of the tutor.
  final String milestone;

  /// What sort of evidence it is, for example `tap`.
  final String kind;

  /// What was recorded: any value of JSON.
  final Object? value;

  /// When it was recorded, on the clock on the wall.
  WallTime get at => WallTime.ofMs(ms);

  bool _is(String milestone, String kind) =>
      this.milestone == milestone && this.kind == kind;
}

/// The questions that the rules ask of the rows of a project.
extension EvidenceRows on List<Evidence> {
  /// The first [kind] row of [milestone] at [sinceMs] or later.
  Evidence? firstOf(String milestone, String kind, {int sinceMs = 0}) =>
      where((row) => row._is(milestone, kind) && row.ms >= sinceMs).firstOrNull;

  /// The last [kind] row of [milestone].
  Evidence? lastOf(String milestone, String kind) =>
      where((row) => row._is(milestone, kind)).lastOrNull;

  /// What the checks of [milestone] said: when one passed first, the last
  /// answer, and whether there was any.
  ({int? passedMs, bool? latest, bool seen}) checksOf(String milestone) {
    final checks = where((row) => row._is(milestone, 'check')).toList();
    final latest = checks.lastOrNull?.value;
    return (
      passedMs: checks.where((row) => row.value == true).firstOrNull?.ms,
      latest: latest is bool ? latest : null,
      seen: checks.isNotEmpty,
    );
  }
}

/// The store of evidence. No row is ever changed or deleted.
extension EvidenceStore on FocusProjects {
  /// Every row of the project [id]; a line that is broken is left out.
  ///
  /// Throws a [FileSystemException] for a file that cannot be read.
  List<Evidence> evidenceOf(String id) {
    final store = file('evidence/$id.jsonl');
    if (!store.existsSync()) return const [];
    final text = utf8.decode(store.readAsBytesSync(), allowMalformed: true);
    final rows = <Evidence>[];
    for (final (index, line) in pythonSplitLines(text).indexed) {
      try {
        final row = rowOf(pythonJsonDecode(line));
        if (row['ms'] is bool) throw const FormatException('ms is no time');
        rows.add(
          Evidence(
            ms: intOf(row.need('ms')),
            milestone: pythonStrOf(row.need('milestone')),
            kind: pythonStrOf(row.need('kind')),
            value: row.need('value'),
          ),
        );
      } on FormatException {
        log('evidence $id line ${index + 1}: skipping malformed row');
      }
    }
    return rows;
  }

  /// Adds a row and returns it.
  Evidence appendEvidence(
    String id,
    String milestone,
    String kind,
    Object? value,
    WallTime now,
  ) {
    final row = Evidence(
      ms: now.ms,
      milestone: milestone,
      kind: kind,
      value: value,
    );
    appendLine(
      file('evidence/$id.jsonl'),
      pythonJsonEncode({
        'ms': row.ms,
        'milestone': milestone,
        'kind': kind,
        'value': value,
      }),
    );
    return row;
  }

  /// Copies [source] beside the rows and returns its new name.
  String storeEvidenceFile(String id, File source, WallTime now) {
    final target = Directory(file('evidence/$id').path)
      ..createSync(recursive: true);
    final bytes = source.readAsBytesSync();
    final plain = source.path
        .split('/')
        .last
        .replaceAll(RegExp('[^A-Za-z0-9._-]', unicode: true), '_');
    final safe = plain.length > 80 ? plain.substring(0, 80) : plain;
    for (var attempt = 0; ; attempt++) {
      final name = '${now.ms}-${attempt == 0 ? '' : '$attempt-'}$safe';
      try {
        File('${target.path}/$name')
          ..createSync(exclusive: true)
          ..writeAsBytesSync(bytes, flush: true);
        return name;
      } on PathExistsException {
        continue;
      }
    }
  }
}

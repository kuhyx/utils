import 'dart:convert';
import 'dart:io';

import 'package:focus_project/focus_project.dart';
import 'package:test/test.dart';

/// The key that signs the ledgers of the tests.
const String testKey = 'a key of the tests';

/// The files of one user in a temporary folder.
class Home {
  Home() : folder = Directory.systemTemp.createTempSync('focus_project') {
    addTearDown(() => folder.deleteSync(recursive: true));
    data.createSync();
    keyFile.writeAsStringSync(' $testKey\n');
  }

  final Directory folder;

  /// What the library warned about.
  final List<String> warnings = [];

  Directory get data => Directory('${folder.path}/data');
  File get keyFile => File('${folder.path}/hmac.key');
  File get leetcode => File('${folder.path}/leetcode.json');
  File get trackerEnv => File('${folder.path}/env');

  /// Starts again with no projects.
  void clear() {
    data
      ..deleteSync(recursive: true)
      ..createSync();
  }

  /// Every file of the projects with its text, by its path.
  Map<String, String> files() => {
    for (final item in data.listSync(recursive: true))
      if (item is File)
        item.path.substring(data.path.length + 1): item.readAsStringSync(),
  };

  /// Projects on these files, at the time that [clock] says.
  FocusProjects projects(DateTime Function() clock, {PhoneCheck? phoneCheck}) =>
      FocusProjects(
        directory: data,
        keyFile: keyFile,
        leetcodeLedger: leetcode,
        trackerEnv: trackerEnv,
        clock: clock,
        log: warnings.add,
        phoneCheck: phoneCheck,
      );

  /// The rows of the signed ledger.
  List<Map<String, Object?>> get ledger =>
      switch (File('${data.path}/ledger.json')) {
        final file when file.existsSync() => [
          ...((jsonDecode(file.readAsStringSync()) as Map)['entries'] as List)
              .cast<Map<String, Object?>>(),
        ],
        _ => [],
      };
}

List<String>? _texts(Object? value) => (value as List?)?.cast<String>();

Day? _day(Object? value) => value == null ? null : Day.parse(value as String);

/// Makes a project from the arguments of `create_project` in Python.
Future<Project> createWith(
  FocusProjects projects,
  String id,
  Map<String, Object?> fields,
) => projects.create(
  id,
  name: fields['name']! as String,
  start: _day(fields['start'])!,
  end: _day(fields['end'])!,
  replaces: _texts(fields['replaces'])!,
  dailyMinutes: fields['daily_minutes']! as int,
  unlockMinutes: fields['unlock_minutes']! as int,
  subjects: _texts(fields['subjects']) ?? const [],
  sitePatterns: _texts(fields['site_patterns']) ?? const [],
  workUrl: fields['work_url'] as String? ?? '',
  kind: fields['kind'] as String? ?? focusKind,
  testAt: switch (fields['test_at']) {
    final String text => WallTime.tryParse(text),
    _ => null,
  },
  inviteUrl: fields['invite_url'] as String? ?? '',
  trips: [
    for (final trip in fields['trips'] as List? ?? const [])
      if (trip case {'start': final start, 'end': final end})
        Trip(_day(start)!, _day(end)!),
  ],
  weekendAnswers: {
    for (final MapEntry(:key, :value)
        in (fields['weekend_answers'] as Map<String, Object?>? ?? const {})
            .entries)
      Day.parse(key): value! as bool,
  },
);

/// Edits a project with the arguments of `apply_update` in Python.
Future<Object?> updateWith(
  FocusProjects projects,
  String id,
  Day today,
  Map<String, Object?> changes,
) async {
  final done = await projects.update(
    id,
    today: today,
    name: changes['name'] as String?,
    start: _day(changes['start']),
    end: _day(changes['end']),
    replaces: _texts(changes['replaces']),
    dailyMinutes: changes['daily_minutes'] as int?,
    unlockMinutes: changes['unlock_minutes'] as int?,
    subjects: _texts(changes['subjects']),
    sitePatterns: _texts(changes['site_patterns']),
    workUrl: changes['work_url'] as String?,
  );
  return [done.project.toJson(), '${done.effectiveFrom}'];
}

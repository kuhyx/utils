import 'dart:io';

import 'package:python_compat/python_compat.dart';

const String _binaries = '_binaries';
const int _reminderHour = 10;
final RegExp _stamp = RegExp(r'^\d{4}-\d\d-\d\dT\d\d-\d\d-\d\d-\d{3}$');

/// The last part of the path of [entity].
String nameOf(FileSystemEntity entity) => PythonPath(entity.path).name;

List<Directory> _foldersIn(Directory folder, bool Function(String) wanted) => [
  for (final entity in folder.listSync())
    if (entity is Directory && wanted(nameOf(entity))) entity,
]..sort((a, b) => compareByCodePoint(a.path, b.path));

/// Every `<repo>_binaries` folder in [data].
List<Directory> binariesIn(Directory data) => data.existsSync()
    ? _foldersIn(data, (name) => name.endsWith(_binaries))
    : const [];

/// Every `<repo>_binaries/feedback` folder that is there.
List<Directory> feedbackIn(Directory data) => [
  for (final folder in binariesIn(data))
    if (Directory('${folder.path}/feedback') case final feedback
        when feedback.existsSync())
      feedback,
];

/// The repo of a [feedback] folder: `codename-game_binaries` is
/// `codename-game`.
String repoOf(Directory feedback) {
  final name = nameOf(feedback.parent);
  return name.substring(0, name.length - _binaries.length);
}

/// The bundles in [feedback], named by the time they were saved, oldest first.
List<Directory> bundlesIn(Directory feedback) =>
    _foldersIn(feedback, _stamp.hasMatch);

/// When the bundle of this name was saved, by the clock on the wall.
///
/// It is in UTC so that no change to summer time moves it. Throws a
/// [FormatException] for a day or an hour that there is none of.
DateTime savedAt(String stamp) {
  final [year, month, day, hour, minute, second, ...] = [
    for (final part in stamp.split(RegExp('[-T]'))) int.parse(part),
  ];
  final time = DateTime.utc(year, month, day, hour, minute, second);
  final date = stamp.substring(0, 19);
  final read = time.toIso8601String().substring(0, 19).replaceAll(':', '-');
  if (year == 0 || read != date) throw FormatException('no such time: $date');
  return time;
}

/// When to remind him: at ten on the day after.
DateTime dueAt(DateTime saved) =>
    DateTime.utc(saved.year, saved.month, saved.day + 1, _reminderHour);

import 'dart:io';

import 'package:focus_project/src/errors.dart';
import 'package:focus_project/src/files.dart';
import 'package:focus_project/src/json.dart';
import 'package:focus_project/src/project.dart';
import 'package:focus_project/src/wall_time.dart';
import 'package:python_compat/lock.dart';
import 'package:python_compat/python_compat.dart';

/// Whether the phone is ready for a trip; null means that nobody could look.
typedef PhoneCheck = bool? Function(Project project, WallTime now);

/// The registry of focus projects, and the files that lie beside it.
///
/// A gate asks [standsDown] and gets an answer in every case.
class FocusProjects {
  /// The projects of this user; a test passes its own files and [clock].
  FocusProjects({
    Directory? directory,
    File? keyFile,
    File? leetcodeLedger,
    File? trackerEnv,
    this.clock = DateTime.now,
    this.log = _toStderr,
    this.phoneCheck,
  }) : directory =
           directory ??
           Directory(
             _env('FOCUS_PROJECT_DATA') ?? '$_home/.local/share/focus_project',
           ),
       keyFile =
           keyFile ??
           File(_env('FOCUS_PROJECT_KEY') ?? '/etc/workout-locker/hmac.key'),
       leetcodeLedger =
           leetcodeLedger ??
           File(
             _env('FOCUS_PROJECT_LEETCODE_LEDGER') ??
                 '$_home/.local/share/leetcode_guard/ledger.json',
           ),
       trackerEnv =
           trackerEnv ??
           File(expandHome(_env('KUHYTRACK_ENV') ?? '~/.config/kuhytrack/env'));

  /// Where all files of the projects are.
  final Directory directory;

  /// The key that signs the ledger.
  final File keyFile;

  /// The ledger of leetcode-guard, which is only read.
  final File leetcodeLedger;

  /// The file that says where the tracker of windows listens.
  final File trackerEnv;

  /// What time it is.
  final DateTime Function() clock;

  /// Where warnings go.
  final void Function(String message) log;

  /// Looks at the phone; null reads the last report of the tutor.
  final PhoneCheck? phoneCheck;

  static void _toStderr(String message) => stderr.writeln(message);

  static String? _env(String name) {
    final value = Platform.environment[name];
    return value == null || value.isEmpty ? null : value;
  }

  static String get _home => Platform.environment['HOME'] ?? '/';

  /// [path] with the home directory in place of its `~`.
  static String expandHome(String path) => path == '~' || path.startsWith('~/')
      ? '$_home${path.substring(1)}'
      : path;

  /// The file called [name] in [directory].
  File file(String name) => File('${directory.path}/$name');

  /// The day on the calendar.
  Day get today => Day.of(clock());

  /// The clock on the wall, cut to milliseconds.
  WallTime get wallNow => WallTime.ofMs((secondsOf(clock()) * 1000).truncate());

  /// Every project, in the order of the file; none if there is no file.
  ///
  /// Throws a [RegistryException] or a [FileSystemException].
  List<Project> list() {
    final registry = file('projects.json');
    if (!registry.existsSync()) return [];
    final Object? json;
    try {
      json = pythonJsonDecodeBytes(registry.readAsBytesSync());
    } on FormatException catch (error) {
      throw RegistryException('unreadable ${registry.path}: ${error.message}');
    }
    final rows = json is Map<String, Object?> ? json['projects'] : null;
    if (rows is! List<Object?>) {
      throw RegistryException(
        "unreadable ${registry.path}: 'projects' is not a list",
      );
    }
    return rows.map(Project.fromJson).toList();
  }

  /// The project that is active on [day], or null.
  ///
  /// Throws a [RegistryException] or a [FileSystemException].
  Project? active(Day day) => activeAmong(list(), day);

  /// Whether the active project stands in for [gate] on [day].
  ///
  /// It never throws. A broken registry means no: the gate stays on.
  bool standsDown(String gate, Day day) {
    try {
      return active(day)?.replacesGate(gate, day) ?? false;
    } on Object catch (error) {
      log('focus projects unreadable, gate $gate stays on: $error');
      return false;
    }
  }

  /// Runs [change] on the list under the lock, then stores the list.
  Future<Project> edit(Project Function(List<Project> projects) change) =>
      withLock(file('projects.lock').path, () async {
        final projects = list();
        final result = change(projects);
        replaceFile(
          file('projects.json'),
          '${pythonJsonEncode({
            'projects': [for (final project in projects) project.toJson()],
          }, indent: 2)}\n',
        );
        return result;
      });
}

/// Where the project [id] is in [projects].
int indexOf(List<Project> projects, String id) {
  final at = projects.indexWhere((project) => project.id == id);
  return at >= 0 ? at : throw UnknownProjectException(id);
}

/// The one of [projects] that is active on [day], or null.
///
/// Throws a [RegistryException] if there are two.
Project? activeAmong(List<Project> projects, Day day) {
  final hits = projects.where((project) => project.covers(day)).toList();
  if (hits.length > 1) {
    throw RegistryException(
      'projects overlap on $day: ${reprOfAll(hits.map((hit) => hit.id))}',
    );
  }
  return hits.firstOrNull;
}

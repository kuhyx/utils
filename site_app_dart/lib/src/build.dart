import 'dart:io';

import 'package:python_compat/lock.dart';
import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/site_app.dart';
import 'package:site_app/src/files.dart';
import 'package:site_app/src/place.dart';
import 'package:site_app/src/reuse.dart';

const int _atOnce = 3;
const List<String> _heavyFiles = ['pubspec.yaml', 'project.godot'];

/// Whether `flutter` is the shim of the board: each build then waits in the
/// queue of the board, which looks after the memory itself.
///
/// A place of ours on top would be held by builds that only wait there, and
/// all others could not even line up.
bool boardQueues(Place place) {
  const executable = 0x49; // 0111
  for (final raw in (place.environment['PATH'] ?? '').split(':')) {
    final program = PythonPath(raw) / 'flutter';
    final stat = File(program.text).statSync();
    if (stat.type == FileSystemEntityType.file && stat.mode & executable != 0) {
      return program.parent == place.home / '.cache/todoImplementer/shims';
    }
  }
  return false;
}

/// Whether [repo] is a Flutter or Godot project, at the root or one folder
/// down. Any other build takes seconds and need not queue.
bool isHeavy(PythonPath repo) {
  bool has(PythonPath folder) => _heavyFiles.any(
    (name) =>
        FileSystemEntity.typeSync((folder / name).text) !=
        FileSystemEntityType.notFound,
  );
  return has(repo) ||
      Directory(
        repo.text,
      ).listSync().whereType<Directory>().any((e) => has(PythonPath(e.path)));
}

/// Runs [body] in one of three places across all sessions: a Flutter build
/// takes 2 to 3 GB.
Future<T> withBuildSlot<T>(
  Place place,
  Future<T> Function() body, {
  Duration poll = const Duration(milliseconds: 300),
}) async {
  Directory(place.live.text).createSync(recursive: true);
  while (true) {
    for (var number = 0; number < _atOnce; number++) {
      final name = 'build${number == 0 ? '' : number}';
      final lock = FileLock.tryOf(place.lock(name));
      if (lock == null) continue;
      try {
        return await body();
      } finally {
        lock.release();
      }
    }
    await Future<void>.delayed(poll);
  }
}

/// Runs the build commands of the apps of one repo.
class Builder {
  /// Builds the apps of [repo]. [queuePlace] is the file in which the queue of
  /// the board keeps the place of this run, so that a repo of several builds
  /// waits there once.
  Builder(this._place, this.repo, this.queuePlace);

  final Place _place;

  /// The repo.
  final PythonPath repo;

  /// The file for the queue of the board.
  final PythonPath queuePlace;

  /// Runs the build command of [app], unless its last build still fits and not
  /// [fresh]; gives false when it used that one.
  Future<bool> build(SiteApp app, {bool fresh = false}) async {
    final stamps = Stamps(_place, repo, app);
    final inputs = await buildKey(_place, repo, app);
    if (!fresh && await stamps.fits(inputs)) return false;
    final queued = boardQueues(_place);
    final environment = {
      if (queued) 'TODOIMPL_BUILD_PLACE': queuePlace.text,
      ..._place.environment,
      'SITE_APP': '1',
      'SITE_NAME': app.name,
      'SITE_BASE': '/apps/${app.name}/',
    };
    Future<int> run() async {
      final process = await Process.start(
        'bash',
        ['-c', app.build],
        workingDirectory: repo.text,
        environment: environment,
        includeParentEnvironment: false,
        mode: ProcessStartMode.inheritStdio,
      );
      return await process.exitCode;
    }

    final code = isHeavy(repo) && !queued
        ? await withBuildSlot(_place, run)
        : await run();
    if (code != 0) {
      throw Refused('build failed with exit $code: ${app.build}');
    }
    // An edit during the build: nobody can say what it holds.
    if (await buildKey(_place, repo, app) == inputs) {
      await stamps.recordBuild(inputs);
    }
    return true;
  }
}

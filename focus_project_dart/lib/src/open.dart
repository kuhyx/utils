import 'dart:io';

import 'package:focus_project/src/project.dart';
import 'package:focus_project/src/projects.dart';

// The tutor may have to start its server first.
const Duration _tutorWait = Duration(seconds: 60);

// A session of its own, so that the app outlives the one who opened it.
const String _ownSession = r'exec setsid --wait "$0" "$@" </dev/null';

/// Where the work of [project] is done; null if it names no site.
String? workUrlOf(Project project) {
  if (project.workUrl.isNotEmpty) return project.workUrl;
  final host = project.sitePatterns
      .map((site) => site.startsWith('*.') ? site.substring(2) : site)
      .where((site) => site.isNotEmpty && !site.contains('*'))
      .firstOrNull;
  return host == null ? null : 'https://$host';
}

/// Takes the user to the place where the work is done.
extension OpenWork on FocusProjects {
  /// Opens the tutor by its script [tutor], then the site of the project.
  ///
  /// The timer starts only if a project is active. The site comes last, so it
  /// ends up in front; [withSite] false leaves it out. False means that nothing
  /// opened.
  Future<bool> openWork({required String tutor, bool withSite = true}) async {
    final project = _activeToday();
    final route = project == null ? '/focus' : '/focus?start=1';
    final opened = await _openTutor(tutor, route);
    final url = project == null || !withSite ? null : workUrlOf(project);
    return url == null ? opened : await _openSite(url) || opened;
  }

  Project? _activeToday() {
    try {
      return active(today);
    } on Exception catch (error) {
      log('focus registry unreadable, opening the tutor only: $error');
      return null;
    }
  }

  Future<bool> _openTutor(String run, String route) async {
    bool failed(Object reason) {
      log('could not open the tutor via $run: $reason');
      return false;
    }

    if (!File(run).existsSync()) return failed('no such file');
    try {
      final started = await Process.start('/bin/sh', [
        '-c',
        _ownSession,
        run,
        '--route',
        route,
      ], mode: ProcessStartMode.inheritStdio);
      var late = false;
      final code = await started.exitCode.timeout(
        _tutorWait,
        onTimeout: () {
          late = true;
          started.kill(ProcessSignal.sigkill);
          return started.exitCode;
        },
      );
      if (late) return failed('no end after ${_tutorWait.inSeconds} seconds');
      return code == 0 || failed('exit code $code');
    } on ProcessException catch (error) {
      return failed(error);
    }
  }

  Future<bool> _openSite(String url) async {
    try {
      await Process.start('xdg-open', [url], mode: ProcessStartMode.detached);
      return true;
    } on ProcessException catch (error) {
      log('could not run xdg-open for $url: ${error.message}');
      return false;
    }
  }
}

import 'dart:io';

import 'package:app_errors/app_errors.dart' show repoSlug;
import 'package:feedback_inbox/src/bundle.dart';
import 'package:feedback_inbox/src/task.dart';
import 'package:feedback_inbox/src/todo.dart';
import 'package:python_compat/python_compat.dart';

const String _marker = '.inbox-imported.json';

/// The marker of a task whose note has our exact title and body.
const int _format = 2;

/// A report this young may still be half written.
const Duration _settle = Duration(seconds: 2);

/// What came of a bundle in a run.
enum Outcome {
  /// It is a task now.
  imported,

  /// It was one before.
  skipped,

  /// A part of it is missing; a later run takes it.
  pending,

  /// The todo app or the disk said no; a later run tries again.
  failed,
}

/// What came of one bundle, for the journal and the exit code.
typedef Result = ({
  Directory bundle,
  Outcome outcome,
  String? task,
  String why,
});

/// Makes the tasks in a todo app, for the repos of the checkouts.
class Importer {
  /// With the todo app and the folder of the checkouts.
  const Importer(this._todo, this._sources);

  final Todo _todo;
  final Directory _sources;

  /// Imports [bundle] if it is complete, or ends what an earlier run began.
  Future<Result> take(Directory feedback, Directory bundle) async {
    Result result(Outcome outcome, {String? task, String why = ''}) =>
        (bundle: bundle, outcome: outcome, task: task, why: why);

    String? task;
    try {
      final marker = '${bundle.path}/$_marker';
      final report = File('${bundle.path}/report.json');
      final repo = repoOf(feedback);
      Map<String, Object?> done;
      final TaskDraft draft;

      if (FileSystemEntity.typeSync(marker) != FileSystemEntityType.notFound) {
        final known = _read(marker);
        if (known == null ||
            pythonTruthOf(known['merged']) ||
            known['format'] == _format) {
          return result(Outcome.skipped);
        }
        final entry = findEntry(feedback, bundle);
        if (entry == null) {
          return result(Outcome.pending, why: 'entry missing for repair');
        }
        draft = buildTask(repo, nameOf(bundle), entry, readReport(report));
        task = known['task_id']! as String;
        done = known;
      } else {
        final entry = findEntry(feedback, bundle);
        if (entry == null || !report.existsSync()) {
          return result(Outcome.pending, why: 'report or entry missing');
        }
        final age = DateTime.now().difference(report.lastModifiedSync());
        if (age < _settle) {
          return result(Outcome.pending, why: 'report.json settling');
        }
        draft = buildTask(repo, nameOf(bundle), entry, readReport(report));
        final ref = await _todo.add(
          repoSlug(_sources, repo),
          draft.title,
          draft.body,
        );
        task = ref.id;
        done = {
          'task_id': ref.id,
          'title': draft.title,
          'due': draft.due,
          'merged': ref.merged,
          if (ref.merged) 'format': _format,
        };
        // The marker comes first: with the task made, no later run may add a
        // second one. A note that was there before is not ours to rewrite.
        if (_write(marker, done) case final error?) {
          return result(
            Outcome.failed,
            task: task,
            why: 'task $task filed but $error',
          );
        }
        if (ref.merged) {
          return result(
            Outcome.imported,
            task: task,
            why: 'merged into an existing note',
          );
        }
      }

      try {
        await _todo.update(task, draft.title, draft.body);
      } on TodoException catch (error) {
        return result(Outcome.failed, task: task, why: 'update: $error');
      }
      final error = _write(marker, {
        ...done,
        'title': draft.title,
        'due': draft.due,
        'format': _format,
      });
      return error == null
          ? result(Outcome.imported, task: task)
          : result(Outcome.failed, task: task, why: error);
    } on TodoException catch (error) {
      return result(Outcome.failed, why: error.message);
    } on FormatException catch (error) {
      return result(Outcome.failed, task: task, why: error.message);
    } on FileSystemException catch (error) {
      return result(Outcome.failed, task: task, why: '$error');
    }
  }
}

/// The marker at [path]; null if it does not name a task.
Map<String, Object?>? _read(String path) {
  final text = pythonReadText(path);
  if (text == null) return null;
  try {
    final data = pythonJsonDecode(text);
    return data is Map<String, Object?> &&
            data['task_id'] is String &&
            data['title'] is String
        ? data
        : null;
  } on FormatException {
    return null;
  }
}

/// Writes the marker at [path]; what went wrong, or null.
String? _write(String path, Map<String, Object?> marker) {
  try {
    File('$path.tmp')
      ..writeAsStringSync('${pythonJsonEncode(marker, indent: 2)}\n')
      ..renameSync(path);
    return null;
  } on FileSystemException catch (error) {
    return 'marker not written: $error';
  }
}

/// Takes every bundle of every game in [data] once.
Future<List<Result>> runOnce(Directory data, Importer importer) async => [
  for (final feedback in feedbackIn(data))
    for (final bundle in bundlesIn(feedback))
      await importer.take(feedback, bundle),
];

/// Does [runOnce] again for up to [wait] while a bundle is not complete.
///
/// A game writes a bundle in pieces and the first one starts the run, so a
/// short wait gets the rest.
Future<List<Result>> runSettled(
  Directory data,
  Importer importer,
  Duration wait, {
  Duration pause = const Duration(seconds: 1),
}) async {
  final clock = Stopwatch()..start();
  while (true) {
    final results = await runOnce(data, importer);
    final waits = results.any((result) => result.outcome == Outcome.pending);
    if (!waits || clock.elapsed >= wait) return results;
    await Future<void>.delayed(pause);
  }
}

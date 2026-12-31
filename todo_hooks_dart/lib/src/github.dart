import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:todo_hooks/src/context.dart';
import 'package:todo_hooks/src/run.dart';

const Duration _patience = Duration(seconds: 20);

/// `gh` is missing, offline or answers nonsense.
class GhError implements Exception {
  /// An error that says [message].
  const GhError(this.message);

  /// What went wrong.
  final String message;

  @override
  String toString() => message;
}

/// A pull request.
typedef PullRequest = ({int number, String body, bool merged});

Future<String?> _gh(Context context, List<String> args) async {
  final Ended ended;
  try {
    ended = await runFor(
      _patience,
      'gh',
      args,
      folder: context.folder,
      environment: context.environment,
    );
  } on ProcessException {
    throw const GhError('gh not installed');
  }
  final (:code, :out, :err) = ended;
  if (code == 0) return out;
  if (code == null) throw const GhError('gh timed out');
  final said = pythonStrip(err);
  // GitHub does not know the commit, as it is not pushed.
  if (said.contains('(HTTP 404)') || said.contains('(HTTP 422)')) return null;
  throw GhError(said.isEmpty ? 'gh exit $code' : said);
}

/// The pull requests that GitHub links to [commit]. Throws a [GhError].
Future<List<PullRequest>> pullRequestsOf(
  Context context,
  (String, String) slug,
  String commit,
) async {
  final (owner, name) = slug;
  final reply = await _gh(context, [
    'api', 'repos/$owner/$name/commits/$commit/pulls', //
  ]);
  if (reply == null) return const [];
  const odd = GhError('unparseable gh output');
  final Object? data;
  try {
    data = pythonJsonDecode(reply);
  } on FormatException {
    throw odd;
  }
  if (data is! List<Object?>) throw odd;
  return [
    for (final pull in data)
      if (pull case {'number': final int number})
        (
          number: number,
          body: switch (pull['body']) {
            final String body => body,
            null => '',
            _ => throw odd,
          },
          merged: (pull['merged_at'] ?? '') != '',
        )
      else
        throw odd,
  ];
}

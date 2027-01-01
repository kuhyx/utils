import 'dart:convert';
import 'dart:io';

/// git did not do what it was asked.
class GitError implements Exception {
  /// With what git says.
  const GitError(this.message);

  /// What git says.
  final String message;
}

/// There is no git to ask.
class NoGit implements Exception {
  /// With the words of the system.
  const NoGit(this.message);

  /// Why it does not start.
  final String message;
}

/// What `git -C repo` prints. It only reads: without optional locks not even
/// the index of a repo is refreshed.
Future<String> git(String repo, List<String> arguments) async {
  final ProcessResult done;
  try {
    done = await Process.run(
      'git',
      ['-C', repo, ...arguments],
      environment: {'GIT_OPTIONAL_LOCKS': '0', 'LC_ALL': 'C'},
      stdoutEncoding: null,
      stderrEncoding: const Utf8Codec(allowMalformed: true),
    );
  } on ProcessException catch (error) {
    throw NoGit(error.message);
  }
  if (done.exitCode != 0) throw GitError('${done.stderr}'.trim());
  return utf8.decode(done.stdout as List<int>, allowMalformed: true);
}

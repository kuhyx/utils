import 'dart:convert';
import 'dart:io';

import 'package:python_compat/python_compat.dart';

/// What git prints about [repo]. Throws when git fails.
String gitOutput(PythonPath repo, List<String> words) {
  final git = Process.runSync(
    'git',
    ['-C', repo.text, ...words],
    stdoutEncoding: const Utf8Codec(allowMalformed: true),
    stderrEncoding: const Utf8Codec(allowMalformed: true),
  );
  if (git.exitCode == 0) return git.stdout as String;
  throw ProcessException('git', words, '${git.stderr}', git.exitCode);
}

/// The name of the folder of the main checkout, also from a worktree.
String mainCheckoutName(PythonPath repo) => PythonPath(
  pythonStrip(
    gitOutput(repo, [
      'rev-parse', '--path-format=absolute', '--git-common-dir', //
    ]),
  ),
).parent.name;

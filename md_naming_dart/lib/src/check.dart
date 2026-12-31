import 'dart:convert';
import 'dart:io';

import 'package:md_naming/src/rules.dart';
import 'package:python_compat/python_compat.dart';

/// Those of [paths] that git ignores; none when [root] is no repo.
///
/// They are the output of some program, and no commit can hold them.
Future<Set<PythonPath>> gitIgnored(
  List<PythonPath> paths,
  PythonPath root,
) async {
  if (paths.isEmpty) return const {};
  final List<String> found;
  try {
    // NUL ends: git quotes a name like `é.md` when lines end in `\n`.
    final git = await Process.start('git', [
      ...['-C', root.text, 'check-ignore', '-z', '--stdin'],
    ]);
    final out = git.stdout.transform(utf8.decoder).join();
    final quiet = git.stderr.drain<void>();
    // git stops reading at the first path it refuses.
    git.stdin.done.ignore();
    git.stdin.add(utf8.encode([for (final p in paths) '${p.text}\x00'].join()));
    git.stdin.close().ignore();
    final (text, _) = await (out, quiet).wait;
    // 0: some ignored. 1: none. 128: no repo.
    if (await git.exitCode != 0) return const {};
    found = text.split('\x00');
  } on ProcessException {
    return const {};
  }
  return {
    for (final path in found)
      if (path.isNotEmpty) PythonPath(path),
  };
}

/// Every markdown file under [root]; excluded folders and links are skipped.
List<PythonPath> markdownUnder(PythonPath root) {
  final out = <PythonPath>[];
  void visit(Directory dir) {
    final List<FileSystemEntity> found;
    try {
      found = dir.listSync(followLinks: false);
    } on FileSystemException {
      return;
    }
    for (final entry in found) {
      final path = PythonPath(entry.path);
      if (entry is Directory) {
        if (!excludedDirs.contains(path.name)) visit(entry);
      } else if (entry is File && isMarkdown(path)) {
        out.add(path);
      }
    }
  }

  visit(Directory(root.text));
  return out;
}

const String _usage = 'usage: check_md_naming [-h] [--all] [paths ...]';

/// The command: 0 clean, 1 on a wrong name, 2 on bad usage.
Future<int> runMdNaming(
  List<String> args, {
  StringSink? out,
  StringSink? err,
  String? cwd,
}) async {
  final (say, warn) = (out ?? stdout, err ?? stderr);
  final here = PythonPath(cwd ?? Directory.current.path);
  int refuse(String why) {
    warn.writeln('$_usage\ncheck_md_naming: error: $why');
    return 2;
  }

  final end = args.indexOf('--');
  final flags = end < 0 ? args : args.sublist(0, end);
  final options = [
    for (final arg in flags)
      if (arg.startsWith('-') && arg.length > 1) arg,
  ];
  if (options.contains('-h') || options.contains('--help')) {
    say.writeln(
      '$_usage\n\nFail if any markdown file breaks the naming convention.\n\n'
      '  --all  check the whole tree under the current directory',
    );
    return 0;
  }
  final odd = options.where((o) => o != '--all');
  if (odd.isNotEmpty) {
    return refuse('unrecognized arguments: ${odd.join(' ')}');
  }
  final all = options.isNotEmpty;
  final named = [
    for (final arg in flags)
      if (!options.contains(arg)) PythonPath(arg),
    if (end >= 0)
      for (final arg in args.skip(end + 1)) PythonPath(arg),
  ];
  if (!all && named.isEmpty) return refuse('give file paths or --all');

  final files = all
      ? markdownUnder(here)
      : [
          for (final path in named)
            if (FileSystemEntity.isFileSync((here / path.text).text)) path,
        ];
  // Only a wrong name can fail, so git is asked about those alone.
  final wrong = [
    for (final path in files)
      if (violationOf(path, cwd: here) case final String why) (path, why),
  ];
  final ignored = await gitIgnored([for (final (path, _) in wrong) path], here);
  wrong
    ..removeWhere((entry) => ignored.contains(entry.$1))
    ..sort((a, b) => compareByCodePoint(a.$1.text, b.$1.text));
  if (wrong.isEmpty) return 0;

  warn.writeln('Markdown-naming gate FAILED: ${wrong.length} problem(s)\n');
  for (final (path, why) in wrong) {
    warn.writeln('  ${path.text}: $why');
  }
  warn.writeln(
    '\nNamespaces: README.md, CLAUDE*.md, DOCS*.md (no TODO*.md)\n'
    'See ~/.claude/skills/md-file-conventions/SKILL.md\n'
    "kuhy's standing answer is yes: fix this yourself, rerun the gate and "
    'push -- do not ask.',
  );
  return 1;
}

import 'dart:io';

import 'package:devstats/src/aggregate.dart';
import 'package:devstats/src/article.dart';
import 'package:devstats/src/discover.dart';
import 'package:devstats/src/git.dart';
import 'package:devstats/src/numstat.dart';
import 'package:devstats/src/refs.dart';
import 'package:devstats/src/render.dart';
import 'package:devstats/src/report_html.dart';
import 'package:python_compat/arguments.dart';
import 'package:python_compat/python_compat.dart';

/// His address always counts.
const String _kuhy = 'krzysztofrudnicki0@gmail.com';

const String _usage = 'usage: devstats [-h] {compare} ...\n';
const String _help =
    '''
$_usage
kuhy's git output vs the 100x article

positional arguments:
  {compare}
    compare   print kuhy's 30/90/300-day numbers beside the article's

options:
  -h, --help  show this help message and exit
''';

const String _compareUsage = '''
usage: devstats compare [-h] [--root ROOT] [--email EMAIL] [--by-repo [N]]
                        [--write] [--html PATH]
''';
const String _compareHelp =
    '''
$_compareUsage
options:
  -h, --help     show this help message and exit
  --root ROOT    directory (or repo) whose child repos are walked (repeatable;
                 given roots replace the default ~/src)
  --email EMAIL  extra author email to count (repeatable;
                 $_kuhy always counts)
  --by-repo [N]  also print the top N repos (terminal only, default N=10)
  --write        rewrite devstats/DOCS-comparison.md
  --html PATH    also write the report page (bar chart + tables) to PATH
''';

const Arguments _options = Arguments(
  options: {
    '--root': Option(again: true),
    '--email': Option(again: true),
    '--by-repo': Option(kind: Kind.integer, alone: 10),
    '--write': Option.flag(),
    '--html': Option(),
  },
);

/// So many repos are read at the same time.
const int _workers = 8;

/// Runs the command line; gives the exit code: 0, 1 for trouble, 2 for wrong
/// words or if there is no repo.
///
/// [environment] has `DEVSTATS_DOC`, the file of `--write`; [now] is in
/// seconds.
Future<int> runDevstats(
  List<String> arguments, {
  Map<String, String>? environment,
  double? now,
  StringSink? out,
  StringSink? err,
}) async {
  final (said, warned) = (out ?? stdout, err ?? stderr);
  final verb = arguments.firstOrNull;
  if (verb == '-h' || verb == '--help') {
    said.write(_help);
    return 0;
  }
  if (verb != 'compare') {
    final why = switch (verb) {
      null => 'the following arguments are required: cmd',
      final word when word.startsWith('-') => 'unknown option: $word',
      final word =>
        'argument cmd: invalid choice: ${pythonReprOf(word)} '
            "(choose from 'compare')",
    };
    warned.write('${_usage}devstats: error: $why\n');
    return 2;
  }
  final Map<String, Object> values;
  try {
    final read = _options.read(arguments.sublist(1));
    if (read.unknown.isNotEmpty) {
      warned.write(
        '${_usage}devstats: error: unrecognized arguments: '
        '${read.unknown.join(' ')}\n',
      );
      return 2;
    }
    values = read.values;
  } on HelpAsked {
    said.write(_compareHelp);
    return 0;
  } on UsageError catch (error) {
    warned.write('${_compareUsage}devstats compare: error: ${error.message}\n');
    return 2;
  }
  try {
    return await _compare(
      values,
      environment ?? Platform.environment,
      now ?? DateTime.now().microsecondsSinceEpoch / 1e6,
      said,
      warned,
    );
  } on FileSystemException catch (error) {
    final why = error.osError?.message ?? error.message;
    warned.writeln('devstats: ${error.path}: $why');
    return 1;
  } on NoGit catch (error) {
    warned.writeln('devstats: git does not start: ${error.message}');
    return 1;
  }
}

Future<int> _compare(
  Map<String, Object> values,
  Map<String, String> environment,
  double now,
  StringSink out,
  StringSink err,
) async {
  List<String> texts(String name) =>
      (values[name] as List<Object>? ?? const []).cast<String>();
  final given = texts('--root');
  final roots = [
    for (final root in given.isEmpty ? ['${environment['HOME']}/src'] : given)
      PythonPath(root),
  ];
  final (:repos, :warnings) = await discover(roots);
  if (repos.isEmpty) {
    final where = roots.map((root) => root.text).join(', ');
    err.writeln('devstats: no git repos under $where');
    return 2;
  }
  final emails = {
    for (final email in [_kuhy, ...texts('--email')]) email.toLowerCase(),
  };
  final since = (now - Span.lifetime.days * daySeconds).truncate();
  final read = await _inTurn(repos, (repo) => _readRepo(repo, emails, since));
  final data = withoutCopies([for (final one in read) one.data]);
  for (final warning in [...warnings, ...read.map((one) => one.warning)]) {
    if (warning != null) err.writeln('warning: $warning');
  }
  Spans spansOf(List<RepoData> some) => {
    for (final span in Span.values) span: Totals.of(some, span.days, now),
  };
  final spans = spansOf(data);
  out.writeln(report(spans));
  final top = values['--by-repo'] as int? ?? 0;
  if (top != 0) {
    out.writeln(
      topRepos([
        for (final repo in data) (repo.name, spansOf([repo])),
      ], top),
    );
  }
  final today = DateTime.fromMicrosecondsSinceEpoch((now * 1e6).round());
  final date = today.toIso8601String().substring(0, 10);
  if (values.containsKey('--write')) {
    final doc = environment['DEVSTATS_DOC'] ?? 'devstats/DOCS-comparison.md';
    File(doc).writeAsStringSync(document(spans, date));
    out.writeln('wrote $doc');
  }
  if (values['--html'] case final String path) {
    final file = PythonPath(path);
    Directory(file.parent.text).createSync(recursive: true);
    File(file.text).writeAsStringSync(page(spans, date));
    out.writeln('report: ${file.text}');
  }
  return 0;
}

/// The commits by [emails] on the default branch of a repo, and its tags. One
/// that git cannot read is left out, with a warning.
Future<({RepoData data, String? warning})> _readRepo(
  Repo repo,
  Set<String> emails,
  int since,
) async {
  ({RepoData data, String? warning}) nothing(List<Tag> tags, String why) => (
    data: (name: repo.name, commits: const [], tags: tags),
    warning: '${repo.name}: $why, skipped',
  );
  try {
    final refs = await listRefs(repo.path);
    final tags = tagsOf(refs);
    final branches = defaultRefs(refs);
    if (branches.isEmpty) {
      return nothing(tags, 'no main/master/origin HEAD branch');
    }
    final commits = [
      for (final commit in await readCommits(repo.path, branches, since))
        if (emails.contains(commit.email)) commit,
    ];
    return (
      data: (name: repo.name, commits: commits, tags: tags),
      warning: null,
    );
  } on GitError catch (error) {
    return nothing(const [], error.message.split('\n').first);
  }
}

/// The answer of [work] for each of [items], a few at a time.
Future<List<R>> _inTurn<T, R>(
  List<T> items,
  Future<R> Function(T item) work,
) async {
  final results = <int, R>{};
  final waiting = items.indexed.iterator;
  Future<void> worker() async {
    while (waiting.moveNext()) {
      final (at, item) = waiting.current;
      results[at] = await work(item);
    }
  }

  await Future.wait([for (var i = 0; i < _workers; i++) worker()]);
  return [for (var at = 0; at < items.length; at++) results[at] as R];
}

import 'dart:io';

import 'package:devstats/src/git.dart';
import 'package:python_compat/python_compat.dart';

/// A repo by its name, and a checkout of it.
typedef Repo = ({String name, String path});

bool _isCheckout(PythonPath folder) =>
    FileSystemEntity.typeSync((folder / '.git').text) !=
    FileSystemEntityType.notFound;

/// The folder itself if it is a checkout, else those right in it.
List<PythonPath> _checkouts(PythonPath root) {
  if (_isCheckout(root)) return [root];
  if (!FileSystemEntity.isDirectorySync(root.text)) return const [];
  return [
    for (final entry in Directory(root.text).listSync(followLinks: false))
      if (FileSystemEntity.isDirectorySync(entry.path) &&
          _isCheckout(PythonPath(entry.path)))
        root / PythonPath(entry.path).name,
  ]..sort((a, b) => a.compareTo(b));
}

/// The repos under [roots], and a warning for each that git cannot read. The
/// worktrees of a repo are that repo.
Future<({List<Repo> repos, List<String> warnings})> discover(
  List<PythonPath> roots,
) async {
  final found = <String, Repo>{};
  final warnings = <String>[];
  for (final path in roots.expand(_checkouts)) {
    try {
      final answer = await git(path.text, [
        ...['rev-parse', '--path-format=absolute', '--git-common-dir'],
      ]);
      final shared = pythonStrip(answer);
      final name = PythonPath(shared).parent.name;
      found.putIfAbsent(shared, () => (name: name, path: path.text));
    } on GitError {
      warnings.add('${path.name}: not a readable git repo, skipped');
    }
  }
  return (
    repos: inOrder(found.values, (a, b) => compareByCodePoint(a.name, b.name)),
    warnings: warnings,
  );
}

/// Sorted, and equal ones stay as they came: `List.sort` may turn them round.
List<T> inOrder<T>(Iterable<T> items, Comparator<T> compare) =>
    (items.indexed.toList()..sort((a, b) {
          final order = compare(a.$2, b.$2);
          return order == 0 ? a.$1 - b.$1 : order;
        }))
        .map((item) => item.$2)
        .toList();

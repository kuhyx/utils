import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/files.dart';
import 'package:repo_contract/src/one_word.dart';
import 'package:repo_contract/src/text_split.dart';
import 'package:repo_contract/src/visibility.dart';

const int _most = 12;
const String _fix =
    "kuhy's rule: each thing on a screen has at most one word. Cut these now: "
    'an icon and one word, or a tooltip with a drawing of what the click does. '
    'How: ~/src/utils/repo_contract/README.md, "Apps use one word". A text he '
    'comes to read goes into [one_word] `content` with a `reason`; a text that '
    'no screen shows may stay.';

/// The numbers of the lines that this edit wrote.
Set<int> writtenLines(Map<String, Object?> event, String src) {
  final result = event['tool_response'];
  final hunks = result is Map ? result['structuredPatch'] : null;
  if (hunks is! List || hunks.isEmpty) {
    // A new file.
    return {for (var n = newlines(src, 0, src.length) + 1; n > 0; n--) n};
  }
  final lines = <int>{};
  for (final hunk in hunks.cast<Map<String, Object?>>()) {
    var at = hunk['newStart']! as int;
    for (final line in (hunk['lines']! as List).cast<String>()) {
      if (line.startsWith('+')) lines.add(at);
      if (!line.startsWith('-') && !line.startsWith(r'\')) at++;
    }
  }
  return lines;
}

/// The top of kuhy's repo that holds [path]; null for no repo and for another
/// person's.
PythonPath? _ownRepo(PythonPath path) {
  for (var top = path.parent; ; top = top.parent) {
    if (pathExists(top / '.git')) {
      final url = originOf(top);
      return url.isEmpty || url.contains('kuhyx/') ? top : null;
    }
    if (top.parent.text == top.text) return null;
  }
}

/// One line for each text over one word that this edit wrote.
List<String> editFindings(Map<String, Object?> event) {
  final given = event['tool_input'];
  if (given is! Map || !given.containsKey('file_path')) return const [];
  final path = PythonPath(pythonStrOf(given['file_path']));
  if (!oneWordSuffixes.any(path.name.endsWith) || !isFile(path)) {
    return const [];
  }
  final real = PythonPath(resolved(path.text));
  final repo = _ownRepo(real);
  if (repo == null) return const [];
  final name = real.relativeTo(repo)!.text;
  final table = oneWordTable(repo);
  if (!isJudged(name, table) || !isApp(repo)) return const [];
  final src = readText(path);
  final lines = writtenLines(event, src);
  final own = ownNames(repo, table, gitFiles(repo));
  return [
    for (final hit in judge(name, src, own))
      if (lines.contains(hit.line)) sayShown(name, hit),
  ];
}

/// Tells Claude at once when an edit writes a text of more than one word.
///
/// Claude Code runs this after each edit with `"asyncRewake": true`: only a
/// finding (exit 2, on [err]) wakes the session. It names just the texts on
/// the lines that this edit wrote, so an app with old long texts stays quiet
/// about those.
int runOneWordHook(List<int> input, StringSink err) {
  final Object? event;
  try {
    event = pythonJsonDecodeBytes(input);
  } on FormatException {
    return 0;
  }
  final found = event is Map<String, Object?>
      ? editFindings(event)
      : const <String>[];
  if (found.isEmpty) return 0;
  err.writeln(
    [
      'More than one word:',
      ...found.take(_most),
      if (found.length > _most) 'and ${found.length - _most} more',
      _fix,
    ].join('\n'),
  );
  return 2;
}

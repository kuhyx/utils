import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/cli.dart';
import 'package:repo_contract/src/contract.dart';
import 'package:repo_contract/src/files.dart';
import 'package:repo_contract/src/infer.dart';
import 'package:repo_contract/src/stacks.dart';
import 'package:repo_contract/src/utils_root.dart';

/// The file [name] of the templates that other repos get a copy of.
PythonPath template(String name) => utilsRoot / 'repo_contract/templates/$name';

/// [text] with the lines [added]: at the end of its Commands section, or in a
/// new one.
String insertLines(String text, List<String> added) {
  if (added.isEmpty) return text;
  if (!hasSection(text)) {
    final gap = text.isEmpty || text.endsWith('\n\n')
        ? ''
        : text.endsWith('\n')
        ? '\n'
        : '\n\n';
    return '$text$gap$heading\n\n${added.join('\n')}\n';
  }
  final lines = pythonSplitLines(text);
  final start = lines.indexWhere((line) => pythonStrip(line) == heading);
  var end = lines.indexWhere((line) => line.startsWith('## '), start + 1);
  if (end < 0) end = lines.length;
  while (end > start + 1 && pythonStrip(lines[end - 1]).isEmpty) {
    end--;
  }
  lines.insertAll(end, added);
  return '${lines.join('\n')}\n';
}

/// The step that runs the tests of the Flutter apps in subfolders.
String _nestedStep(List<String> apps) =>
    '''

# Flutter apps in subfolders (added by repo_contract bootstrap): a change under
# one runs that app's tests; the rest of this script sees only the other files.
for app in ${apps.join(' ')}; do
    rest=()
    hit=0
    for f in "\${CHANGED[@]}"; do
        if [[ "\$f" == "\$app/"* ]]; then hit=1; else rest+=("\$f"); fi
    done
    if [[ \$hit -eq 1 ]]; then
        echo "\$app: $flutterTest"
        (cd "\$app" && $flutterTest)
    fi
    CHANGED=("\${rest[@]}")
done
''';

/// [script] with that step when [repo] has such apps. It goes right after the
/// template has collected CHANGED, so before each of its early exits.
String withNestedFlutter(String script, PythonPath repo) {
  final apps = nestedFlutterApps(repo);
  if (apps.isEmpty) return script;
  const mark = '\ndone < <({ git diff --name-only HEAD';
  final at = script.indexOf('\n', script.indexOf(mark) + 1) + 1;
  return script.substring(0, at) + _nestedStep(apps) + script.substring(at);
}

/// What a repo lacks of the Commands section and its script. Nothing that is
/// there is ever overwritten.
class Bootstrap {
  /// Reads [repo].
  factory Bootstrap(PythonPath repo) {
    final stacks = detectStacks(repo);
    final proposal = propose(repo, stacks);
    final doc = _docPath(repo);
    final text = isFile(doc) ? needText(doc) : '';
    final (present, _) = parseEntries(text);
    return Bootstrap._(repo, stacks, proposal, doc, text, [
      for (final line in proposal.lines)
        if (!present.containsKey(line.substring(2, line.indexOf(':')))) line,
    ], _scriptFor(repo, proposal));
  }

  const Bootstrap._(
    this.repo,
    this.stacks,
    this.proposal,
    this.doc,
    this.text,
    this.missing,
    this.script,
  );

  /// The repo.
  final PythonPath repo;

  /// Its stacks.
  final List<String> stacks;

  /// The whole section as it would be.
  final Proposal proposal;

  /// The file to edit.
  final PythonPath doc;

  /// What is in it now.
  final String text;

  /// The lines it lacks.
  final List<String> missing;

  /// The template of the script it lacks; null without one.
  final PythonPath? script;

  /// CLAUDE.md, through a link; else AGENTS.md; else a new CLAUDE.md.
  static PythonPath _docPath(PythonPath repo) {
    final claude = repo / 'CLAUDE.md';
    if (pathExists(claude)) return fullPath(claude.text);
    return isFile(repo / 'AGENTS.md') ? repo / 'AGENTS.md' : claude;
  }

  static PythonPath? _scriptFor(PythonPath repo, Proposal proposal) {
    if (proposal.values['test-changed'] != '`$testChanged`' ||
        pathExists(repo / testChanged)) {
      return null;
    }
    final own = template('${proposal.stack}.sh');
    if (isFile(own)) return own;
    // The Flutter step does the work.
    return nestedFlutterApps(repo).isEmpty ? null : template('shell.sh');
  }

  /// Writes it all, and says what it did.
  List<String> apply() {
    final done = <String>[];
    if (!pathExists(repo / 'CLAUDE.md') && isFile(repo / 'AGENTS.md')) {
      Link((repo / 'CLAUDE.md').text).createSync('AGENTS.md');
      done.add('symlinked CLAUDE.md -> AGENTS.md');
    }
    if (missing.isNotEmpty) {
      writeText(doc, insertLines(text, missing));
      done.add('wrote ${missing.length} line(s) to ${doc.name}');
    }
    if (script case final script?) {
      final body = withNestedFlutter(needText(script), repo);
      writeText(repo / testChanged, body, runs: true);
      done.add('created $testChanged from ${script.name}');
    }
    return done;
  }
}

const Command _command = Command(
  'bootstrap',
  'Shows the Commands section and test script that a repo lacks.',
  flags: {'--write': 'write them; nothing that is there is overwritten'},
  options: {'--repo': 'the repo'},
  needs: {'--repo'},
);

/// The command: 0, or 2 for a path that is not a git repo.
int runBootstrap(List<String> args, {StringSink? out, StringSink? err}) {
  final (say, warn) = (out ?? stdout, err ?? stderr);
  final (given, code) = _command.read(args, say, warn);
  if (given == null) return code;
  final repo = fullPath(given.values['--repo']);
  if (!isFolder(repo) || !pathExists(repo / '.git')) {
    warn.writeln('bootstrap: $repo is not a git repo');
    return 2;
  }
  final Bootstrap plan;
  try {
    plan = Bootstrap(repo);
  } on Unreadable catch (error) {
    warn.writeln('bootstrap: unreadable: $error');
    return 2;
  }
  final stacks = plan.stacks.isEmpty ? 'unknown' : plan.stacks.join(', ');
  final script = plan.script == null
      ? 'none to create'
      : '$testChanged <- ${plan.script!.name}';
  say.writeln('# ${repo.name} (stack: $stacks)');
  if (plan.missing.isEmpty) {
    say.writeln('(Commands section already complete)');
  } else {
    plan.missing.forEach(say.writeln);
  }
  say.writeln('# script: $script');
  for (final note in plan.proposal.notes) {
    say.writeln('# note: $note');
  }
  if (given.on.contains('--write')) {
    try {
      for (final action in plan.apply()) {
        say.writeln('# $action');
      }
    } on FileSystemException catch (error) {
      warn.writeln('bootstrap: $error');
      return 1;
    }
  }
  return 0;
}

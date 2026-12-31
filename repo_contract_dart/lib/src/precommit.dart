import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/files.dart';

/// The pre-commit config of a repo.
const String precommitName = '.pre-commit-config.yaml';
const String _local = '  - repo: local';

/// The config of a repo cannot take the hook as it stands.
class HookError implements Exception {
  /// Says why.
  const HookError(this.message);

  /// The reason, for a person.
  final String message;

  @override
  String toString() => message;
}

/// Whether the config is missing or has no `id: hook`.
bool needsHook(PythonPath repo, String hook) {
  final target = repo / precommitName;
  return !isFile(target) || !needText(target).contains('id: $hook');
}

/// Puts [snippet], without its comment lines, at the end of the last local
/// hooks list. As text: a trip through a YAML writer would drop the comments
/// that say why each hook is there.
void writeHook(PythonPath repo, String snippet) {
  final target = repo / precommitName;
  final body = isFile(target)
      ? needText(target)
      : 'repos:\n$_local\n    hooks:\n';
  final lines = (body.endsWith('\n') ? body : '$body\n').split('\n')
    ..removeLast();
  final start = lines.lastIndexWhere(
    (line) => pythonStrip('|$line') == '|$_local',
  );
  if (start < 0) {
    throw HookError(
      '$target has no `$_local` block to add the hook to; '
      'add one by hand, then re-run',
    );
  }
  final next = lines.indexWhere((l) => l.startsWith('  - repo:'), start + 1);
  final block = snippet
      .replaceFirst(RegExp(r'\n+$'), '')
      .split('\n')
      .where((line) => !line.startsWith('#'));
  lines.insertAll(next < 0 ? lines.length : next, ['', ...block]);
  writeText(target, '${lines.join('\n')}\n');
}

/// Where the lines of [hook] start and end, without the blank ones after it.
(int, int) _block(PythonPath repo, List<String> lines, String hook) {
  final start = lines.indexOf('      - id: $hook');
  if (start < 0) {
    throw HookError(
      '${repo / precommitName} has the $hook hook, but not as a line '
      '`      - id: $hook`; fix it by hand, then re-run',
    );
  }
  var end = lines.indexWhere(
    (line) => line.startsWith('      - ') || line.startsWith('  - '),
    start + 1,
  );
  if (end < 0) end = lines.length;
  while (pythonStrip(lines[end - 1]).isEmpty) {
    end--;
  }
  return (start, end);
}

/// The `key:` line of a hook that is there, as written; null without one.
String? hookLine(PythonPath repo, String hook, String key) {
  final lines = needText(repo / precommitName).split('\n');
  final (start, end) = _block(repo, lines, hook);
  return lines
      .getRange(start, end)
      .where((line) => line.startsWith('        $key:'))
      .firstOrNull;
}

/// Puts [line] in place of the `key:` line of a hook that is there, or after
/// its last line.
void setHookLine(PythonPath repo, String hook, String key, String line) {
  final target = repo / precommitName;
  final lines = needText(target).split('\n');
  final (start, end) = _block(repo, lines, hook);
  final at = lines.indexWhere((l) => l.startsWith('        $key:'), start);
  if (at >= 0 && at < end) {
    lines[at] = line;
  } else {
    lines.insert(end, line);
  }
  writeText(target, lines.join('\n'));
}

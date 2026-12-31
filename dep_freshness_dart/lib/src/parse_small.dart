import 'dart:convert';
import 'dart:io';

import 'package:dep_freshness/src/lines.dart';
import 'package:dep_freshness/src/models.dart';
import 'package:dep_freshness/src/versions.dart';
import 'package:python_compat/python_compat.dart';
import 'package:python_config/python_config.dart';

/// The constraint of a workflow that builds with several versions.
const String matrix = 'matrix';
const Set<String> _channels = {'stable', 'beta', 'master', 'main', 'dev'};

/// A pin of a tool the repo builds with.
Dep toolchainDep(
  String name,
  String value,
  PythonPath path,
  int line, {
  String? pinned,
  bool caretOk = false,
}) => Dep(
  ecosystem: 'toolchain',
  name: name,
  constraint: value,
  path: path,
  line: line,
  pinned: pinned,
  caretOk: caretOk,
);

/// `.fvmrc`: the Flutter of this repo. A channel name is no version.
List<Dep> parseFvm(PythonPath path) {
  final text = pythonReadText(path.text);
  if (text == null) return const [];
  try {
    final data = pythonJsonDecode(text);
    final raw = data is Map ? data['flutter'] : null;
    final value = pythonTruthOf(raw) ? pythonStrip(pythonTextOf(raw)) : '';
    if (value.isEmpty) return const [];
    final pinned = _channels.contains(value) ? null : exactPin(value);
    return [toolchainDep('flutter', value, path, 1, pinned: pinned)];
  } on FormatException {
    return const [];
  }
}

/// `.nvmrc` or `.python-version`: the first line is the version of [tool].
List<Dep> parseVersionFile(PythonPath path, String tool) {
  final text = pythonStrip(pythonReadText(path.text) ?? '');
  if (text.isEmpty) return const [];
  final value = pythonStrip(pythonSplitLines(text).first);
  return [toolchainDep(tool, value, path, 1, pinned: exactPin(value))];
}

final RegExp _require = RegExp(r'^\s*([^\s()]+)\s+(v\S+)');

/// `go.mod`: each `require` is a pin. `// indirect` ones are not ours.
List<Dep> parseGoMod(PythonPath path) {
  final deps = <Dep>[];
  var inBlock = false;
  final lines = pythonSplitLines(pythonReadText(path.text) ?? '');
  for (final (i, raw) in lines.indexed) {
    final at = raw.indexOf('//');
    var line = pythonStrip(at < 0 ? raw : raw.substring(0, at));
    if (line.startsWith('go ')) {
      final value = pythonStrip(line.substring(3));
      deps.add(toolchainDep('go', value, path, i + 1, caretOk: true));
      continue;
    }
    if (line.startsWith('require (')) {
      inBlock = true;
      continue;
    }
    if (inBlock && line == ')') {
      inBlock = false;
      continue;
    }
    if (line.startsWith('require ')) {
      line = pythonStrip(line.substring(8));
    } else if (!inBlock) {
      continue;
    }
    final match = _require.firstMatch(line);
    if (match == null) continue;
    if (at >= 0 && raw.substring(at).contains('indirect')) continue;
    deps.add(
      Dep(
        ecosystem: 'gomod',
        name: match[1]!,
        constraint: match[2]!,
        path: path,
        line: i + 1,
        pinned: match[2]!.replaceFirst(RegExp('^v+'), ''),
      ),
    );
  }
  return deps;
}

/// Whether [path] is in a `.github/workflows` folder.
bool isWorkflow(PythonPath path) {
  final parts = path.parts;
  return const {'.yml', '.yaml'}.contains(path.suffix) &&
      parts.length > 2 &&
      parts[parts.length - 2] == 'workflows' &&
      parts[parts.length - 3] == '.github';
}

final RegExp _pin = RegExp(r'(?:^|[{,])\s*(flutter|node|python)-version:(.*)$');
const Set<String> _noVersion = {..._channels, 'lts', 'latest'};
// `3.x` is the newest already.
final RegExp _wildcard = RegExp(r'^\d+(\.\d+)*\.x$|^x$');

/// A workflow: the versions CI builds with. A version matrix is a finding.
List<Dep> parseWorkflow(PythonPath path) {
  final deps = <Dep>[];
  final lines = pythonSplitLines(pythonReadText(path.text) ?? '');
  for (final (i, line) in lines.indexed) {
    final match = _pin.firstMatch(line);
    if (match == null) continue;
    final value = pythonStrip(
      pythonStrip(match[2]!.split('#').first).replaceFirst(RegExp(r'}+$'), ''),
    ).replaceAll(RegExp('^["\']+|["\']+\$'), '');
    if (value.startsWith(r'${{') ||
        _noVersion.contains(value) ||
        _wildcard.hasMatch(value)) {
      continue;
    }
    final many = value.isEmpty || value.startsWith('[');
    deps.add(
      toolchainDep(
        match[1]!,
        many ? matrix : value,
        path,
        i + 1,
        pinned: many ? null : exactPin(value),
      ),
    );
  }
  return deps;
}

final RegExp _repoDb = RegExp(r'^\s*repo\s*=\s*\S+\.db\s*$', multiLine: true);

/// Whether [path] is a `*.lock` whose first 4 KB name the `.db` of a repo.
bool isPacmanLock(PythonPath path) {
  if (!path.name.endsWith('.lock')) return false;
  try {
    final file = File(path.text).openSync();
    try {
      final head = utf8.decode(file.readSync(4096), allowMalformed: true);
      return _repoDb.hasMatch(head);
    } finally {
      file.closeSync();
    }
  } on FileSystemException {
    return false;
  }
}

/// A pacman lock: one `key=value` per line, one package.
List<Dep> parsePacmanLock(PythonPath path) {
  final fields = <String, (String, int)>{};
  for (final (i, raw) in looseLines(path).indexed) {
    final line = pythonStrip(raw);
    final at = line.indexOf('=');
    if (line.startsWith('#') || at < 0) continue;
    fields.putIfAbsent(
      pythonStrip(line.substring(0, at)),
      () => (pythonStrip(line.substring(at + 1)), i + 1),
    );
  }
  (String, int) field(String key) => fields[key] ?? ('', 0);
  final (name, nameLine) = field('name');
  final repo = field('repo').$1;
  if (name.isEmpty || repo.isEmpty) return const [];
  final (version, line) = field('version');
  final sha = field('sha256').$1.toLowerCase();
  return [
    Dep(
      ecosystem: 'pacman-repo',
      name: '$repo#$name',
      constraint: version,
      path: path,
      line: line > 0 ? line : nameLine,
      pinned: version.isEmpty ? null : version,
      locked: sha.isEmpty ? null : sha,
    ),
  ];
}

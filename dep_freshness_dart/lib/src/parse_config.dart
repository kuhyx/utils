import 'package:dep_freshness/src/git_sources.dart';
import 'package:dep_freshness/src/lines.dart';
import 'package:dep_freshness/src/models.dart';
import 'package:dep_freshness/src/parse_small.dart';
import 'package:dep_freshness/src/versions.dart';
import 'package:python_compat/python_compat.dart';
import 'package:python_config/python_config.dart';

/// A section of a manifest; one that is no map declares nothing.
Map<Object?, Object?> _section(Object? data, String key) => switch (data) {
  final Map<Object?, Object?> map => switch (map[key]) {
    final Map<Object?, Object?> section => section,
    _ => const {},
  },
  _ => const {},
};

/// What [decode] makes of the file; null when it cannot be read.
Object? _load(PythonPath path, Object? Function(String) decode) {
  final text = pythonReadText(path.text);
  if (text == null) return null;
  try {
    return decode(text);
  } on FormatException {
    return null;
  }
}

String? _orNull(String text) => text.isEmpty ? null : text;

/// The package and the version of a tag `<package>-v<version>`.
(String, String) _splitTag(String ref) {
  final at = ref.lastIndexOf('-v');
  return at < 0 ? ('', ref) : (ref.substring(0, at), ref.substring(at + 2));
}

Dep _tagDep(String name, String url, String ref, PythonPath path, int line) {
  final (package, version) = _splitTag(ref);
  return Dep(
    ecosystem: 'gittag',
    name: tagName(url, package.isEmpty ? name : package),
    constraint: ref,
    path: path,
    line: line,
    pinned: _orNull(version),
  );
}

/// The lint packages go with the SDK, so a caret range is allowed.
const Set<String> _caretAllowed = {
  ..._sdkPackages,
  'flutter_lints',
  'very_good_analysis',
  'lints',
};

/// These come with Flutter: no registry has a version of them.
const Set<String> _sdkPackages = {
  'flutter',
  'flutter_test',
  'flutter_localizations',
  'flutter_driver',
  'flutter_web_plugins',
  'integration_test',
  'sky_engine',
};
const String _overrides = 'dependency_overrides';

/// `pubspec.yaml`, with what its `pubspec.lock` resolved to, if there is one.
List<Dep> parsePubspec(PythonPath path) {
  final data = _load(path, pythonYamlDecode);
  if (data is! Map || data.isEmpty) return const [];
  final lines = lineIndex(path, const {
    'environment',
    'dependencies',
    'dev_dependencies',
    _overrides,
  });
  final lock = _load(path.parent / 'pubspec.lock', pythonYamlDecode);
  final locks = {
    for (final MapEntry(:key, :value) in _section(lock, 'packages').entries)
      if (value is Map && pythonTruthOf(value['version']))
        pythonTextOf(key): pythonTextOf(value['version']),
  };
  final deps = <Dep>[];
  final sdk = _section(data, 'environment')['sdk'];
  if (sdk is String) {
    deps.add(
      toolchainDep(
        'dart',
        sdk,
        path,
        lines['sdk'] ?? 0,
        pinned: exactPin(sdk),
        caretOk: true,
      ),
    );
  }
  for (final section in const [
    'dependencies',
    'dev_dependencies',
    _overrides,
  ]) {
    for (final MapEntry(:key, value: spec) in _section(data, section).entries) {
      final name = pythonTextOf(key);
      final line = lines[name] ?? 0;
      if (spec is Map) {
        // A path, hosted or sdk package has no registry version.
        final git = _section(spec, 'git');
        if (!pythonTruthOf(git['ref'])) continue;
        final url = pythonTruthOf(git['url']) ? pythonTextOf(git['url']) : '';
        final dep = _tagDep(name, url, pythonTextOf(git['ref']), path, line);
        deps.add(section == _overrides ? dep.asOverride() : dep);
        continue;
      }
      if (_sdkPackages.contains(name)) continue;
      final constraint = spec == null ? '' : pythonTextOf(spec);
      deps.add(
        Dep(
          ecosystem: 'pub',
          name: name,
          constraint: constraint,
          path: path,
          line: line,
          pinned: exactPin(constraint),
          locked: locks[name],
          caretOk: _caretAllowed.contains(name),
          override: section == _overrides,
        ),
      );
    }
  }
  return deps;
}

const List<String> _npmSections = [
  'dependencies',
  'devDependencies',
  'optionalDependencies',
  'peerDependencies',
  'resolutions',
  'overrides',
];
final RegExp _npmLocal = RegExp(
  r'^(?:file:|link:|workspace:|git\+|github:|npm:)',
);

/// `package.json`, with the pins of node and of the package manager.
List<Dep> parsePackageJson(PythonPath path) {
  final data = _load(path, pythonJsonDecode);
  if (data is! Map || data.isEmpty) return const [];
  final lines = lineIndex(path);
  final deps = <Dep>[];
  final node = _section(data, 'engines')['node'];
  if (node is String) {
    deps.add(
      toolchainDep(
        'node',
        node,
        path,
        lines['node'] ?? 0,
        pinned: exactPin(node),
        caretOk: true,
      ),
    );
  }
  void add(String name, String spec, int line, [String section = '']) =>
      deps.add(
        Dep(
          ecosystem: 'npm',
          name: name,
          constraint: spec,
          path: path,
          line: line,
          pinned: exactPin(spec),
          override: section == 'resolutions' || section == 'overrides',
          peer: section == 'peerDependencies',
        ),
      );
  final manager = data['packageManager'];
  if (manager is String && manager.contains('@')) {
    final at = manager.lastIndexOf('@');
    final version = manager.substring(at + 1);
    add(manager.substring(0, at), version, lines['packageManager'] ?? 0);
  }
  for (final section in _npmSections) {
    // A package that is a peer and a dev dependency has two lines.
    final own = sectionIndex(path, section);
    for (final MapEntry(:key, value: spec) in _section(data, section).entries) {
      if (spec is! String || _npmLocal.hasMatch(spec)) continue;
      add('$key', spec, own['$key'] ?? lines['$key'] ?? 0, section);
    }
  }
  return deps;
}

/// `Cargo.toml`. A bare `1.0` is a caret range there: a pin has three parts.
List<Dep> parseCargo(PythonPath path) {
  final data = _load(path, pythonTomlDecode);
  final lines = lineIndex(path);
  final deps = <Dep>[];
  for (final section in const [
    'dependencies',
    'dev-dependencies',
    'build-dependencies',
  ]) {
    for (final MapEntry(:key, value: spec) in _section(data, section).entries) {
      var constraint = '';
      if (spec is Map) {
        if (spec.containsKey('path') || spec.containsKey('git')) continue;
        if (pythonTruthOf(spec['version'])) {
          constraint = pythonTextOf(spec['version']);
        }
      } else {
        constraint = pythonTextOf(spec);
      }
      if (constraint.isEmpty) continue;
      final bare = pythonStrip(constraint).replaceFirst(RegExp('^='), '');
      final pinned = exactPin(bare);
      final full = pinned != null && '.'.allMatches(pinned).length >= 2;
      deps.add(
        Dep(
          ecosystem: 'cargo',
          name: '$key',
          constraint: constraint,
          path: path,
          line: lines['$key'] ?? 0,
          pinned: full ? pinned : null,
        ),
      );
    }
  }
  return deps;
}

const String _name = r'^\s*([A-Za-z0-9][A-Za-z0-9._-]*)(?:\[[^\]]*\])?\s*';
final RegExp _requirement = RegExp('$_name(.*)\$');
// `name @ git+<url>@<package>-v1.2.3`: how the shared libraries are taken.
final RegExp _direct = RegExp(
  _name + r'@\s*git\+(\S+?)@([A-Za-z0-9_.-]+-v[0-9][^\s#]*)',
);
// `name @ https://.../x.whl` is one file, which PyPI does not have.
final RegExp _file = RegExp(r'\s@\s*https?://');
final RegExp _skipped = RegExp(r'^(?:-|#|git\+|http://|https://|\.|/)');

/// One requirement as pip reads it; null when no registry has it.
Dep? _pythonDep(String raw, PythonPath path, int Function(String name) lineOf) {
  final direct = _direct.firstMatch(pythonStrip(raw.split(';').first));
  if (direct != null) {
    final (name, ref) = (direct[1]!, direct[3]!);
    var line = lineOf(name);
    // In a TOML list no key names the line.
    if (line == 0) {
      line = looseLines(path).indexWhere((l) => l.contains(ref)) + 1;
    }
    return _tagDep(name, direct[2]!, ref, path, line);
  }
  final text = pythonStrip(raw.split('#').first.split(';').first);
  if (text.isEmpty || _skipped.hasMatch(text) || _file.hasMatch(text)) {
    return null;
  }
  final match = _requirement.firstMatch(text);
  if (match == null) return null;
  final constraint = pythonStrip(match[2]!);
  return Dep(
    ecosystem: 'pypi',
    name: match[1]!,
    constraint: constraint.isEmpty ? '(unconstrained)' : constraint,
    path: path,
    line: lineOf(match[1]!),
    pinned: constraint.startsWith('==') ? exactPin(constraint) : null,
  );
}

/// `requirements*.txt`.
List<Dep> parseRequirements(PythonPath path) => [
  for (final (i, raw) in pythonSplitLines(
    pythonReadText(path.text) ?? '',
  ).indexed)
    ?_pythonDep(raw, path, (_) => i + 1),
];

/// `pyproject.toml`: the dependencies, the extras and the groups.
List<Dep> parsePyproject(PythonPath path) {
  final data = _load(path, pythonTomlDecode);
  final project = _section(data, 'project');
  final lines = lineIndex(path);
  final requires = project['requires-python'];
  return [
    if (requires is String)
      toolchainDep(
        'python',
        requires,
        path,
        lines['requires-python'] ?? 0,
        caretOk: true,
      ),
    for (final group in [
      project['dependencies'],
      ..._section(project, 'optional-dependencies').values,
      ..._section(data, 'dependency-groups').values.map(
        // A group can hold a table that includes another group.
        (group) => group is List ? group.whereType<String>().toList() : null,
      ),
    ])
      if (group is List)
        for (final requirement in group)
          ?_pythonDep(
            pythonTextOf(requirement),
            path,
            (name) => lines[name] ?? 0,
          ),
  ];
}

// JitPack takes a commit as a version; hex digits only is one.
final RegExp _commit = RegExp(r'^[0-9a-f]{7,40}$');

/// The version that a catalog value spells, a rich one included.
String _rich(Object? value) {
  if (value is! Map) return pythonTruthOf(value) ? pythonTextOf(value) : '';
  for (final key in const ['strictly', 'require', 'prefer']) {
    if (pythonTruthOf(value[key])) return pythonTextOf(value[key]);
  }
  return '';
}

/// The name of a library or plugin, its own version, and the `[versions]` key
/// it takes its version from.
(String, String, String?)? _coordinates(Object? entry, {required bool plugin}) {
  if (entry is String) {
    final parts = entry.split(':');
    final own = plugin ? 1 : 2;
    if (parts.length < own) return null;
    final version = parts.length > own ? parts[own] : '';
    return (parts.take(own).join(':'), version, null);
  }
  if (entry is! Map) return null;
  String field(String key) =>
      pythonTruthOf(entry[key]) ? pythonTextOf(entry[key]) : '';
  final module = field('module');
  final name = plugin
      ? field('id')
      : (module.isEmpty ? '${field('group')}:${field('name')}' : module);
  if (name.replaceAll(':', '').isEmpty) return null;
  final version = entry['version'];
  if (version is Map && pythonTruthOf(version['ref'])) {
    return (name, '', pythonTextOf(version['ref']));
  }
  return (name, _rich(version), null);
}

/// A Gradle version catalog. The line is the one of the version, where the fix
/// goes; an entry with no version gets it from a BOM.
List<Dep> parseCatalog(PythonPath path) {
  final data = _load(path, pythonTomlDecode);
  final versions = _section(data, 'versions');
  final lines = lineIndex(path);
  final deps = <Dep>[];
  for (final section in const ['libraries', 'plugins']) {
    final plugin = section == 'plugins';
    for (final MapEntry(:key, :value) in _section(data, section).entries) {
      final found = _coordinates(value, plugin: plugin);
      if (found == null) continue;
      final (id, own, ref) = found;
      final version = ref == null ? own : _rich(versions[ref]);
      if (version.isEmpty) continue;
      final name = plugin ? '$id:$id.gradle.plugin' : id;
      final commit =
          name.startsWith(jitpackPrefix) && _commit.hasMatch(version);
      deps.add(
        Dep(
          ecosystem: commit ? 'gitcommit' : 'maven',
          name: name,
          constraint: version,
          path: path,
          line: lines[ref] ?? lines['$key'] ?? 0,
          pinned: commit ? version : exactPin(version),
        ),
      );
    }
  }
  return deps;
}

final RegExp _distribution = RegExp(
  r'gradle-(\d+(?:\.\d+)*(?:-[0-9A-Za-z.-]+?)?)-(?:bin|all)\.zip',
);

/// `gradle-wrapper.properties`: the Gradle that the wrapper downloads.
List<Dep> parseWrapper(PythonPath path) {
  final lines = pythonSplitLines(pythonReadText(path.text) ?? '');
  final at = lines.indexWhere((line) => line.startsWith('distributionUrl='));
  if (at < 0) return const [];
  final version = _distribution.firstMatch(lines[at])?[1] ?? '';
  return [
    toolchainDep('gradle', version, path, at + 1, pinned: exactPin(version)),
  ];
}

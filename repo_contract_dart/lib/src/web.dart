import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/files.dart';
import 'package:repo_contract/src/infer.dart';
import 'package:repo_contract/src/repo_config.dart';
import 'package:repo_contract/src/sources.dart';

/// The table in repo-contract.toml.
const String agentReadyTable = 'agent_ready';

/// The script that starts the gate.
const String agentReadyShim = 'scripts/check_agent_ready.sh';

/// The id of the hook.
const String agentReadyHook = 'agent-ready';
const List<String> _modes = ['dist', 'url', 'skip'];
const List<String> _optional = ['build', 'install', 'act', 'files'];
const String _defaultFiles =
    r'^(src/|public/|index\.html$|(vite|astro)\.config\.[cm]?[jt]s$'
    r'|package\.json$|pnpm-lock\.yaml$|package-lock\.json$|yarn\.lock$'
    r'|repo-contract\.toml$)';
final List<String> _configs = [
  for (final tool in ['vite', 'astro'])
    for (final end in ['js', 'ts', 'mjs', 'mts', 'cjs', 'cts'])
      '$tool.config.$end',
];
final RegExp _outDir = RegExp(
  'outDir[$pythonSpaceClass]*:[$pythonSpaceClass]*[\'"]([^\'"]+)[\'"]',
);

/// The `[agent_ready]` table of a repo: how the AgentReady checker sees it.
///
///     [agent_ready]
///     dist = "dist"                              # build output folder, or
///     url = "https://site.example"               # live site, or
///     skip = "self-hosted app behind auth"       # no website: the reason
///     build = "pnpm run build"                   # dist only, optional
///     install = "pnpm install --frozen-lockfile" # dist only
///     act = true                                 # optional: also act items
///     files = "^(src/|public/)"                  # optional: what starts it
class AgentReady {
  /// One [mode] (dist, url or skip) with its [target].
  const AgentReady(
    this.mode,
    this.target, {
    this.build,
    this.install,
    this.act = false,
    this.files,
  });

  /// `dist`, `url` or `skip`.
  final String mode;

  /// The folder, the address or the reason.
  final String target;

  /// The command that builds the folder.
  final String? build;

  /// The command that installs what the build needs.
  final String? install;

  /// Whether the act items run too.
  final bool act;

  /// Which staged files start the hook.
  final String? files;

  /// The `files:` pattern of the hook.
  String get hookFiles => files ?? _defaultFiles;

  /// The table as TOML (a JSON string is a TOML string).
  String render() => [
    '[$agentReadyTable]',
    '$mode = ${pythonJsonEncode(target)}',
    for (final (key, value) in [('build', build), ('install', install)])
      if (value != null && value.isNotEmpty)
        '$key = ${pythonJsonEncode(value)}',
    if (act) 'act = true',
    if (files != null) 'files = ${pythonJsonEncode(files)}',
    '',
  ].join('\n');
}

/// `./out/` is `out`; a path that leaves the repo is refused.
String _cleanDist(String value) {
  final path = PythonPath(value);
  if (path.text.startsWith('/') || path.parts.contains('..')) {
    throw ConfigError(
      'dist must be a relative path inside the repo: ${pythonReprOf(value)}',
    );
  }
  return path.text;
}

String? _string(Map<String, Object?> table, String key) {
  final value = table[key];
  if (value is String?) return value;
  throw ConfigError("'$key' must be a string");
}

AgentReady _parse(Map<String, Object?> table) {
  final unknown =
      table.keys
          .where((key) => !_modes.contains(key) && !_optional.contains(key))
          .toList()
        ..sort(compareByCodePoint);
  if (unknown.isNotEmpty) {
    throw ConfigError(
      'unknown key(s) in [$agentReadyTable]: ${unknown.join(', ')}',
    );
  }
  final modes = _modes.where(table.containsKey).toList();
  if (modes.length != 1) {
    throw ConfigError(
      '[$agentReadyTable] needs exactly one of: ${_modes.join(', ')}',
    );
  }
  final [mode] = modes;
  final target = table[mode];
  if (target is! String || pythonStrip(target).isEmpty) {
    throw ConfigError("'$mode' must be a non-empty string");
  }
  final (build, install) = (_string(table, 'build'), _string(table, 'install'));
  if (mode != 'dist' && '${build ?? ''}${install ?? ''}'.isNotEmpty) {
    throw const ConfigError("'build'/'install' only apply to dist mode");
  }
  if (mode == 'url' && !target.startsWith(RegExp('https?://'))) {
    throw ConfigError('url must be http(s)://: ${pythonReprOf(target)}');
  }
  final act = table['act'] ?? false;
  if (act is! bool) throw const ConfigError("'act' must be true or false");
  final place = mode == 'dist' ? _cleanDist(target) : target;
  final files = _string(table, 'files');
  if (files != null) {
    try {
      RegExp(files);
    } on FormatException catch (error) {
      throw ConfigError("'files' is not a valid regex: ${error.message}");
    }
  }
  return AgentReady(
    mode,
    place,
    build: build,
    install: install,
    act: act,
    files: files, //
  );
}

/// The settings of [repo]; null when it has none.
AgentReady? loadAgentReady(PythonPath repo) {
  final data = readConfig(repo);
  if (data == null || !data.containsKey(agentReadyTable)) return null;
  final table = data[agentReadyTable];
  if (table is Map<String, Object?>) return _parse(table);
  throw const ConfigError(
    "'$agentReadyTable' must be a table: [$agentReadyTable]",
  );
}

String _installCommand(PythonPath repo) => switch (packageManager(repo)) {
  'npm' => isFile(repo / 'package-lock.json') ? 'npm ci' : 'npm install',
  final other => '$other install --frozen-lockfile',
};

/// Settings for a node repo that is clearly a site: a `build` script, and a
/// config of Vite or Astro or an index.html. Other sites are never guessed.
AgentReady? detectAgentReady(PythonPath repo) {
  if (!packageScripts(repo).containsKey('build')) return null;
  final configs = _configs.map((name) => repo / name).where(isFile).toList();
  if (configs.isEmpty && !isFile(repo / 'index.html')) return null;
  final out = configs
      .map((path) => _outDir.firstMatch(readText(path))?[1])
      .nonNulls
      .firstOrNull;
  return AgentReady(
    'dist',
    _cleanDist(out ?? 'dist'),
    build: '${packageManager(repo)} run build',
    install: _installCommand(repo),
  );
}

/// Whether the pre-commit config of [repo] has the hook.
bool hasAgentReadyHook(PythonPath repo) =>
    readText(repo / '.pre-commit-config.yaml').contains('id: $agentReadyHook');

/// What is wrong with the AgentReady gate of [repo].
List<String> agentReadyProblems(PythonPath repo) {
  const fix = 'run ~/src/utils/scripts/install_repo_contract_gate.sh';
  final AgentReady? settings;
  final bool undeclared;
  try {
    settings = loadAgentReady(repo);
    undeclared = settings == null && detectAgentReady(repo) != null;
  } on ConfigError catch (error) {
    return ['$configName: ${error.message}'];
  }
  if (settings == null) {
    const missing =
        'web build detected but $configName has no [$agentReadyTable] table: '
        '$fix, or declare skip = "<why this is not a website>"';
    return [if (undeclared) missing];
  }
  const isSet = '[$agentReadyTable] is set but';
  return [
    if (settings.mode != 'skip') ...[
      if (!hasAgentReadyHook(repo))
        '$isSet no $agentReadyHook hook in pre-commit: $fix',
      if (!isFile(repo / agentReadyShim))
        '$isSet $agentReadyShim is missing: $fix',
    ],
  ];
}

import 'package:python_compat/python_compat.dart';
import 'package:python_config/python_config.dart';
import 'package:repo_contract/src/files.dart';
import 'package:repo_contract/src/launcher_label.dart';
import 'package:repo_contract/src/repo_config.dart';
import 'package:repo_contract/src/shlex.dart';

const String _table = 'site_app';
const List<String> _kinds = ['tool', 'game'];
const List<String> _required = [
  'name', 'title', 'summary', 'kind', 'build', 'dist', //
];
const List<String> _optional = ['limits', 'allow', 'phone_only', 'android'];
final RegExp _slug = RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$');
const Set<String> _reserved = {'catalog', 'shared'};
final RegExp _script = RegExp(r'\.(sh|py|mjs|js|ts)$');

/// The Android app around the same build: its name and the folder of its icons.
typedef AndroidApp = ({String label, String icon});

/// One browser app of a repo. Empty [limits] and no [android] when the table
/// has none; [phoneOnly] keeps it off the site.
typedef SiteApp = ({
  String name,
  String title,
  String summary,
  String kind,
  String build,
  String dist,
  String limits,
  List<String> allow,
  bool phoneOnly,
  AndroidApp? android,
});

/// What a repo offers: apps, or in `skip` the reason for none.
typedef SiteConfig = ({List<SiteApp> apps, String? skip});

String _text(Map<String, Object?> table, String key) {
  final value = table[key];
  if (value is! String || pythonStrip(value).isEmpty) {
    throw ConfigError('$key must be a non-empty string');
  }
  if (value.contains('<FILL IN>')) throw ConfigError('$key is still <FILL IN>');
  return pythonStrip(value);
}

String _inside(String value, String key) {
  if (value.startsWith('/') || PythonPath(value).parts.contains('..')) {
    throw ConfigError('$key must be a path inside the repo');
  }
  return value;
}

AndroidApp _android(Object? table) {
  if (table is! Map<String, Object?> ||
      table.keys.any((key) => key != 'label' && key != 'icon')) {
    throw const ConfigError(
      'android must be a table with label and, if need be, icon',
    );
  }
  final label = _text(table, 'label');
  final wrong = labelProblems(label);
  if (wrong.isNotEmpty) {
    throw ConfigError('android label: ${wrong.join('; ')}');
  }
  final icon = _text({'icon': 'assets/icon', ...table}, 'icon');
  return (label: label, icon: _inside(icon, 'android icon'));
}

SiteApp _app(Map<String, Object?> table) {
  final unknown =
      table.keys
          .where((key) => !_required.contains(key) && !_optional.contains(key))
          .toList()
        ..sort(compareByCodePoint);
  if (unknown.isNotEmpty) {
    throw ConfigError('unknown key(s): ${unknown.join(', ')}');
  }
  final values = {for (final key in _required) key: _text(table, key)};
  final name = values['name']!;
  if (!_slug.hasMatch(name) || _reserved.contains(name)) {
    throw ConfigError('name ${pythonReprOf(name)} is not a usable URL slug');
  }
  if (!_kinds.contains(values['kind'])) {
    throw ConfigError('kind must be one of ${_kinds.join(', ')}');
  }
  final dist = _inside(values['dist']!, 'dist');
  final allow = table['allow'] ?? const <Object?>[];
  if (allow is! List || !allow.every((text) => text is String && text != '')) {
    throw const ConfigError('allow must be a list of non-empty strings');
  }
  final limits = table.containsKey('limits') ? _text(table, 'limits') : '';
  final android = table.containsKey('android')
      ? _android(table['android'])
      : null;
  final phoneOnly = table['phone_only'] ?? false;
  if (phoneOnly is! bool || (phoneOnly && android == null)) {
    throw const ConfigError(
      'phone_only must be true or false, and needs the android table',
    );
  }
  return (
    name: name,
    title: values['title']!,
    summary: values['summary']!,
    kind: values['kind']!,
    build: values['build']!,
    dist: dist,
    limits: limits,
    allow: allow.cast<String>(),
    phoneOnly: phoneOnly,
    android: android,
  );
}

/// What [repo] offers; null without the table.
///
///     [site_app]                      # or several [[site_app]] tables
///     name = "todo"                   # the end of its address
///     title = "Todo"
///     summary = "Notes and tasks, kept in your browser."
///     kind = "tool"                   # tool | game
///     build = "scripts/build_site_app.sh"
///     dist = "build/site"
///     limits = "No sync."             # optional: what the browser cannot do
///     allow = ["text"]                # optional: what the leak scan may meet
///     phone_only = true               # optional: only the Android app
///
///     [site_app.android]              # optional: the build as an Android app
///     label = "Todo"
///     icon = "assets/icon"            # optional
///
///     [site_app]
///     skip = "a library, nothing to open"
SiteConfig? loadSiteConfig(PythonPath repo) {
  final path = repo / configName;
  if (!isFile(path)) return null;
  final Object? raw;
  try {
    final text = pythonReadText(path.text);
    if (text == null) throw const FormatException('not UTF-8');
    raw = pythonTomlDecode(text)[_table];
  } on FormatException catch (error) {
    throw ConfigError('unreadable $configName: ${error.message}');
  }
  if (raw == null) return null;
  if (raw is Map<String, Object?> && raw.containsKey('skip')) {
    final reason = _text(raw, 'skip');
    if (raw.length > 1) {
      throw const ConfigError('skip stands alone: drop it or the other keys');
    }
    if (reason.runes.length < 10) {
      throw const ConfigError('skip needs a real reason');
    }
    return (apps: const [], skip: reason);
  }
  final tables = raw is Map<String, Object?> ? [raw] : raw;
  if (tables is! List || tables.any((one) => one is! Map<String, Object?>)) {
    throw const ConfigError('must be a table or an array of tables');
  }
  final apps = tables.cast<Map<String, Object?>>().map(_app).toList();
  if (apps.map((app) => app.name).toSet().length != apps.length) {
    throw const ConfigError('two apps share one name');
  }
  return (apps: apps, skip: null);
}

/// The script that [build] starts with, if [repo] does not have it.
String? _missingScript(PythonPath repo, String build) {
  final words = shellSplit(build);
  if (words == null) return build;
  for (final word in words.take(2)) {
    if (word.contains('/') && _script.hasMatch(word)) {
      return isFile(repo / word) ? null : word;
    }
  }
  return null;
}

/// How [repo] breaks the rule for a browser version.
///
/// kuhy, 2026-12-22: "make it a new requirement for all repos that they need to
/// work and be as functional as possible if deployed on my site", "i only meant
/// public repos". So only a [public] repo owes a table; one that is there must
/// be right anywhere.
List<String> siteAppProblems(PythonPath repo, {required bool public}) {
  final SiteConfig? config;
  try {
    config = loadSiteConfig(repo);
  } on ConfigError catch (error) {
    return ['site-app: [$_table] in $configName: ${error.message}'];
  }
  if (config == null) {
    const missing =
        'site-app: no [$_table] table in $configName: every public repo ships '
        'a browser version for kuhy.duckdns.org/apps, or a skip reason '
        '(~/src/utils/site_app/CLAUDE.md)';
    return [if (public) missing];
  }
  return [
    for (final app in config.apps)
      if (_missingScript(repo, app.build) case final missing?)
        'site-app: ${app.name}: build script $missing does not exist',
  ];
}

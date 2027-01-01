import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/gate.dart';

/// The table in repo-contract.toml.
const String wcagTable = 'wcag';
const Set<String> _keys = {
  'skip',
  'dist',
  'build',
  'serve',
  'url',
  'pages',
  'scenes',
};

/// The `[wcag]` table of a repo: where its pages are. No table is needed when
/// `[agent_ready]` or `[site_app]` says it already.
///
///     [wcag]
///     dist = "web/dist"            # the folder with the pages, or
///     url = "http://127.0.0.1:8123" # the address that `serve` answers on
///     serve = "scripts/demo.sh"    # with url: starts the site, made-up data
///     build = "pnpm run build"     # optional
///     pages = ["/", "/about/"]     # optional: these, not every .html
///     scenes = ["document.querySelector('#menu').click()"]  # optional: what
///                                  # opens the parts that are closed at first
///     skip = "no page a person opens"
class WcagSettings {
  /// Settings with a [dist] or a [url]; or a reason to [skip].
  const WcagSettings({
    this.skip,
    this.dist,
    this.build,
    this.serve,
    this.url,
    this.pages = const [],
    this.scenes = const [],
  });

  /// Why there is nothing to check.
  final String? skip;

  /// The folder with the pages, from the top of the repo.
  final String? dist;

  /// What makes [dist].
  final String? build;

  /// What starts the site at [url].
  final String? serve;

  /// Where the site answers.
  final String? url;

  /// The pages to check; empty for all.
  final List<String> pages;

  /// Scripts that each open one more state of a page.
  final List<String> scenes;
}

String? _text(Map<String, Object?> table, String key) {
  final value = table[key];
  if (value == null) return null;
  if (value is! String || pythonStrip(value).isEmpty) {
    throw ConfigError('[$wcagTable] $key must be a non-empty string');
  }
  if (key == 'dist' &&
      (value.startsWith('/') || PythonPath(value).parts.contains('..'))) {
    throw const ConfigError('[$wcagTable] dist must be inside the repo');
  }
  return value;
}

List<String> _texts(Map<String, Object?> table, String key) =>
    switch (table[key]) {
      null => const [],
      final List<Object?> all when all.every((one) => one is String) =>
        all.cast<String>(),
      _ => throw ConfigError('[$wcagTable] $key must be a list of strings'),
    };

/// Where the pages of [repo] are, one for each site; empty when it has none
/// that are known.
List<WcagSettings> loadWcag(PythonPath repo) {
  final table = readConfig(repo)?[wcagTable];
  if (table != null) {
    if (table is! Map<String, Object?>) {
      throw const ConfigError("'$wcagTable' must be a table: [$wcagTable]");
    }
    final unknown = table.keys.where((key) => !_keys.contains(key)).toList()
      ..sort();
    if (unknown.isNotEmpty) {
      throw ConfigError(
        'unknown key(s) in [$wcagTable]: ${unknown.join(', ')}',
      );
    }
    final modes = ['skip', 'dist', 'url'].where(table.containsKey);
    if (modes.length > 1) {
      throw const ConfigError('[$wcagTable] takes one of: skip, dist, url');
    }
    if (modes.isNotEmpty) {
      return [
        WcagSettings(
          skip: _text(table, 'skip'),
          dist: _text(table, 'dist'),
          build: _text(table, 'build'),
          serve: _text(table, 'serve'),
          url: _text(table, 'url'),
          pages: _texts(table, 'pages'),
          scenes: _texts(table, 'scenes'),
        ),
      ];
    }
  }
  final extra = table is Map<String, Object?> ? table : <String, Object?>{};
  final (pages, scenes) = (_texts(extra, 'pages'), _texts(extra, 'scenes'));
  final site = loadAgentReady(repo);
  if (site != null && site.mode != 'skip') {
    return [
      WcagSettings(
        dist: site.mode == 'dist' ? site.target : null,
        url: site.mode == 'url' ? site.target : null,
        build: site.build,
        pages: pages,
        scenes: scenes,
      ),
    ];
  }
  final apps = loadSiteConfig(repo)?.apps ?? const <SiteApp>[];
  return [
    for (final app in apps)
      WcagSettings(
        dist: app.dist,
        build: app.build,
        pages: pages,
        scenes: scenes,
      ),
  ];
}

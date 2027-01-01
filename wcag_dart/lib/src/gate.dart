import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/gate.dart';
import 'package:wcag/src/audit.dart';
import 'package:wcag/src/serve.dart';
import 'package:wcag/src/settings.dart';

const int _tail = 30;
const int _most = 60;
const Duration _startPatience = Duration(seconds: 60);

const Command _command = Command(
  'check_wcag',
  'Fails when a page of the repo is under WCAG 2.2 level AAA.',
  flags: {
    '--all': 'every finding, not the first $_most',
    '--built': 'the folder is built already: no build in a copy',
  },
  options: {
    '--repo': 'the repo; the current folder by default',
    '--dist': 'check this folder and read no settings',
    '--url': 'check this address and read no settings',
    '--pages': 'paths with a comma between them',
    '--only': 'these checks: axe, target, focus, edge, reflow, spacing, prose',
  },
);

/// What one run started, to be stopped whatever happens.
class _Run {
  Process? _child;
  Directory? _copy;
  FolderServer? _server;

  Future<void> stop() async {
    await _server?.stop();
    final child = _child;
    if (child != null) Process.killPid(-child.pid, ProcessSignal.sigkill);
    for (var tries = 5; tries > 0 && (_copy?.existsSync() ?? false); tries--) {
      try {
        _copy!.deleteSync(recursive: true);
      } on FileSystemException {
        sleep(const Duration(milliseconds: 50));
      }
    }
  }

  /// A process group of its own, so `stop` reaches what it starts too.
  Future<Process> _start(String command, String folder) async =>
      _child = await Process.start(
        'setsid',
        ['bash', '-c', command],
        workingDirectory: folder,
        environment: {'pnpm_config_verify_deps_before_run': 'false'},
      );

  /// Builds in a copy of [repo] and returns the copy.
  Future<String?> build(PythonPath repo, String command, StringSink err) async {
    final top = _copy = Directory.systemTemp.createTempSync('wcag-');
    final copy = PythonPath(top.path) / repo.name;
    Directory(copy.text).createSync();
    await populate(repo, copy);
    final child = await _start(command, copy.text);
    await child.stdin.close();
    const decoder = Utf8Decoder(allowMalformed: true);
    final said = await Future.wait([
      child.stdout.transform(decoder).join(),
      child.stderr.transform(decoder).join(),
    ]);
    final code = await child.exitCode;
    _child = null;
    if (code == 0) return copy.text;
    final lines = const LineSplitter().convert(said.join());
    err
      ..writeln(
        lines.skip(lines.length > _tail ? lines.length - _tail : 0).join('\n'),
      )
      ..writeln('wcag: build failed (exit $code): $command');
    return null;
  }

  Future<String> folder(Directory dist) async {
    final server = _server = await FolderServer.start(dist);
    return server.url;
  }

  /// Starts the site of [command] and waits until [url] answers.
  Future<void> serve(String command, String url, String folder) async {
    final child = await _start(command, folder);
    unawaited(child.stdout.drain<void>());
    unawaited(child.stderr.drain<void>());
    final client = HttpClient();
    final end = DateTime.now().add(_startPatience);
    while (true) {
      try {
        final response = await (await client.getUrl(Uri.parse(url))).close();
        await response.drain<void>();
        client.close();
        return;
      } on IOException {
        if (DateTime.now().isAfter(end)) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    }
  }
}

bool _isCanvas(Directory dist) =>
    File('${dist.path}/flutter_bootstrap.js').existsSync() ||
    File('${dist.path}/main.dart.js').existsSync();

final _flutter = RegExp(r'^[^#\n]*\bflutter build web\b', multiLine: true);
final _pages = RegExp(r'\b(pnpm|npm|npx|astro|vite|hugo|cp -r|rsync)\b');
const String _measured = 'wcag: a Flutter app: its widget tests measure it';

/// Whether [build] makes a Flutter app and no page beside it. A web release
/// takes a minute and a turn in the build queue, only to be left out after.
bool _buildsCanvas(PythonPath repo, String build) {
  final scripts = [
    for (final word in build.split(' '))
      if (word.isNotEmpty) File('${repo.text}/$word'),
  ].where((one) => one.existsSync());
  final words = [
    build,
    for (final one in scripts) one.readAsStringSync(),
  ].join('\n');
  return _flutter.hasMatch(words) && !_pages.hasMatch(words);
}

int _report(
  Map<String, List<Finding>> results,
  String base,
  StringSink say,
  StringSink warn, {
  required bool all,
}) {
  final lines = <String, Set<String>>{};
  for (final MapEntry(key: page, value: findings) in results.entries) {
    for (final (:rule, :where, :what) in findings) {
      lines
          .putIfAbsent('$rule: $where: $what', () => {})
          .add(page.replaceFirst(base, ''));
    }
  }
  final pages = results.length;
  if (lines.isEmpty) {
    say.writeln('wcag: $pages views hold WCAG 2.2 AAA');
    return 0;
  }
  for (final MapEntry(key: line, value: pages)
      in all ? lines.entries : lines.entries.take(_most)) {
    final rest = pages.length > 1 ? ' and ${pages.length - 1} more' : '';
    warn.writeln('wcag: $line [${pages.first}$rest]');
  }
  warn.writeln('wcag: ${lines.length} finding(s) in $pages views');
  return 1;
}

/// The gate: 0 pass or nothing to check, 1 fail, 2 wrong settings.
Future<int> runWcagGate(
  List<String> args, {
  StringSink? out,
  StringSink? err,
  Directory? scripts,
}) async {
  final (say, warn) = (out ?? stdout, err ?? stderr);
  final (given, code) = _command.read(args, say, warn);
  if (given == null) return code;
  final repo = fullPath(given.values['--repo']);
  final List<WcagSettings> sites;
  try {
    final (dist, url) = (given.values['--dist'], given.values['--url']);
    sites = dist != null || url != null
        ? [WcagSettings(dist: dist, url: url)]
        : loadWcag(repo);
  } on ConfigError catch (error) {
    warn.writeln('wcag: $configName: ${error.message}');
    return 2;
  }
  if (sites.isEmpty) say.writeln('wcag: no website in this repo');
  var worst = 0;
  for (final site in sites) {
    final code = await _check(site, repo, given, say, warn, scripts);
    if (code > worst) worst = code;
  }
  return worst;
}

Future<int> _check(
  WcagSettings settings,
  PythonPath repo,
  Given given,
  StringSink say,
  StringSink warn,
  Directory? scripts,
) async {
  if (settings.skip case final reason?) {
    say.writeln('wcag: skipped: $reason');
    return 0;
  }
  final run = _Run();
  final signals = [
    for (final (signal, code) in [
      (ProcessSignal.sigterm, 143),
      (ProcessSignal.sigint, 130),
    ])
      signal.watch().listen((_) async {
        await run.stop();
        exit(code);
      }),
  ];
  try {
    var folder = given.values.containsKey('--dist') ? '' : '${repo.text}/';
    final build = settings.build;
    if (build != null && !given.on.contains('--built')) {
      if (settings.url == null && _buildsCanvas(repo, build)) {
        say.writeln(_measured);
        return 0;
      }
      final copy = await run.build(repo, build, warn);
      if (copy == null) return 1;
      folder = '$copy/';
    }
    final String base;
    var pages = [...settings.pages, ...?given.values['--pages']?.split(',')];
    if (settings.url case final url?) {
      base = url.endsWith('/') ? url.substring(0, url.length - 1) : url;
      if (settings.serve case final serve?) await run.serve(serve, url, folder);
      if (pages.isEmpty) pages = ['/'];
    } else {
      final dist = Directory('$folder${settings.dist}');
      if (!dist.existsSync()) {
        warn.writeln('wcag: ${dist.path} is missing: build it first');
        return 1;
      }
      if (_isCanvas(dist)) {
        say.writeln(_measured);
        return 0;
      }
      base = await run.folder(dist);
      if (pages.isEmpty) pages = pagesIn(dist);
      if (pages.isEmpty) {
        warn.writeln('wcag: no page in ${dist.path}');
        return 1;
      }
    }
    final results = await auditPages(
      [for (final page in pages) '$base$page'],
      scripts: scripts ?? Directory('${utilsRoot.text}/wcag_dart/page'),
      scenes: settings.scenes,
      only: given.values['--only']?.split(',').toSet(),
    );
    return _report(results, base, say, warn, all: given.on.contains('--all'));
  } on IOException catch (error) {
    warn.writeln('wcag: $error');
    return 1;
  } finally {
    await run.stop();
    for (final signal in signals) {
      unawaited(signal.cancel());
    }
  }
}

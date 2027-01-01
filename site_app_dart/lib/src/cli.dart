import 'dart:async';
import 'dart:io';

import 'package:args/args.dart';
import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/site_app.dart';
import 'package:site_app/src/build.dart';
import 'package:site_app/src/files.dart';
import 'package:site_app/src/fold.dart';
import 'package:site_app/src/place.dart';
import 'package:site_app/src/publish.dart';
import 'package:site_app/src/pyodide.dart';
import 'package:site_app/src/serve.dart';
import 'package:site_app/src/smoke.dart';

final ArgParser _parser = ArgParser()
  ..addFlag('help', abbr: 'h', negatable: false)
  ..addCommand(
    'publish',
    ArgParser()
      ..addFlag('help', abbr: 'h', negatable: false)
      ..addOption('repo')
      ..addOption('only')
      ..addFlag('no-build', negatable: false)
      ..addFlag('fresh', negatable: false)
      ..addFlag('check', negatable: false)
      ..addFlag('debug-apk', negatable: false)
      ..addOption('shots'),
  )
  ..addCommand(
    'smoke',
    ArgParser()
      ..addFlag('help', abbr: 'h', negatable: false)
      ..addOption('name')
      ..addOption('shots'),
  )
  ..addCommand(
    'pyodide',
    ArgParser()..addFlag('help', abbr: 'h', negatable: false),
  )
  ..addCommand(
    'serve',
    ArgParser()
      ..addFlag('help', abbr: 'h', negatable: false)
      ..addOption('port', defaultsTo: '8099'),
  );

const String _usage =
    '''
usage: publish [--repo PATH] [--only NAME] [--no-build] [--fresh] [--check]
               [--debug-apk] [--shots DIR]
       smoke URL --name NAME [--shots DIR]
       pyodide [VERSION]
       serve ROOT [--port PORT]

publish  builds the browser app of a repo, checks it, and puts it on the site.
         It runs the `build` command of each [site_app] table (env SITE_APP=1,
         SITE_NAME, SITE_BASE=/apps/<name>/), copies `dist` aside, puts
         sandbox.js first in every page, scans for private strings, folds
         styles and scripts into the page, loads it on a desktop and on a
         phone, then swaps it into the served folder in one rename. An app with
         a [site_app.android] table goes on the app store as an Android app
         too. --check stops before both, but packs the APK. A `phone_only` app
         never goes on the site.
           --fresh      build and check even when nothing changed
           --debug-apk  with --check: an APK that chrome://inspect can open
smoke    loads one app on a desktop and on a phone and fails on anything
         broken; prints one JSON object
pyodide  puts Pyodide $pyodideVersion, or VERSION, at /apps/shared/pyodide/
serve    serves ROOT, which holds <name>/index.html, as /apps/ on this machine

Exit 0 published or passed, 1 refused, 2 bad arguments.''';

/// Runs the command in [arguments] and returns the exit code.
Future<int> runSiteApp(
  List<String> arguments, {
  Map<String, String>? environment,
  IOSink? out,
  IOSink? err,
}) async {
  final run = _Run(
    Place(environment ?? Platform.environment),
    out ?? stdout,
    err ?? stderr,
  );
  try {
    return await run.start(_parser.parse(arguments));
  } on FormatException catch (error) {
    run.err.writeln('site_app: ${error.message}\n\n$_usage');
    return 2;
  } on Refused catch (error) {
    run.err.writeln('REFUSED: $error');
    return 1;
  }
}

/// A build in `/tmp` takes memory and a browser does too: neither may outlive
/// a program that is told to stop.
void cleanUpOnSignals() {
  for (final (signal, code) in [
    (ProcessSignal.sigint, 130),
    (ProcessSignal.sigterm, 143),
  ]) {
    signal.watch().listen((_) async {
      try {
        await stopBrowsers().timeout(const Duration(seconds: 5));
      } on Object {
        // It ends either way.
      }
      dropScratch();
      exit(code);
    });
  }
}

PythonPath _whole(String path) =>
    resolved(PythonPath(Directory.current.path) / path);

class _Run {
  _Run(this.place, this.out, this.err);

  final Place place;
  final IOSink out;
  final IOSink err;

  /// Flushed, so that it stays in order with what a build command prints.
  Future<void> _say(String line) async {
    out.writeln(line);
    await out.flush();
  }

  Future<int> start(ArgResults options) async {
    final command = options.command;
    if (options.flag('help') || (command?.flag('help') ?? false)) {
      await _say(_usage);
      return 0;
    }
    switch (command) {
      case ArgResults(name: 'publish', rest: []):
        return await _publish(command);
      case ArgResults(name: 'smoke', rest: [final url]):
        final name = command.option('name');
        if (name == null) throw const FormatException('--name is missing');
        final shots = command.option('shots');
        final verdict = await smokeTest(
          url,
          name,
          shots: shots == null ? null : PythonPath(shots),
        );
        await _say(pythonJsonEncode(verdict, indent: 1));
        return passed(verdict) ? 0 : 1;
      case ArgResults(name: 'pyodide', rest: [] || [_]):
        final wanted = command.rest.firstOrNull ?? pyodideVersion;
        final fresh = await installPyodide(place, wanted);
        await _say('pyodide $wanted: ${fresh ? 'installed' : 'already there'}');
        return 0;
      case ArgResults(name: 'serve', rest: [final root]):
        final port = int.tryParse(command.option('port')!);
        if (port == null) throw const FormatException('--port takes a number');
        final server = await serveApps(_whole(root), port: port);
        await _say('http://127.0.0.1:${server.port}/apps/');
        return await Completer<int>().future;
      default:
        throw const FormatException('publish, smoke, pyodide or serve?');
    }
  }

  /// Publishes every app of the repo; keeps going past a refused one.
  Future<int> _publish(ArgResults options) async {
    final repo = _whole(options.option('repo') ?? '.');
    final SiteConfig? config;
    try {
      config = loadSiteConfig(repo);
    } on ConfigError catch (error) {
      err.writeln('[site_app]: ${error.message}');
      return 1;
    }
    if (config == null) {
      err.writeln('${repo.name}: no [site_app] table in repo-contract.toml');
      return 1;
    }
    if (config.skip case final why?) {
      await _say('${repo.name}: skipped, $why');
      return 0;
    }
    final shots = options.option('shots');
    final publisher = Publisher(place, repo, (
      build: !options.flag('no-build'),
      fresh: options.flag('fresh'),
      check: options.flag('check'),
      debugApk: options.flag('debug-apk'),
      shots: shots == null ? place.cache / 'shots' : PythonPath(shots),
    ), _say);
    final only = options.option('only');
    final apps = config.apps.where((app) => only == null || app.name == only);
    return await withScratch('site-app-place-', (folder) async {
      final builder = Builder(place, repo, folder / 'place');
      var code = 0;
      for (final app in apps) {
        try {
          await publisher.run(app, builder);
        } on Refused catch (error) {
          err.writeln('${app.name}: REFUSED: $error');
          code = 1;
        } on IOException catch (error) {
          err.writeln('${app.name}: REFUSED: $error');
          code = 1;
        }
      }
      return code;
    });
  }
}

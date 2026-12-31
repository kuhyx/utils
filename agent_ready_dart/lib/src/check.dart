import 'dart:io';

import 'package:agent_ready/src/checks_act.dart';
import 'package:agent_ready/src/checks_find.dart';
import 'package:agent_ready/src/checks_read.dart';
import 'package:agent_ready/src/context.dart';
import 'package:agent_ready/src/report.dart';
import 'package:agent_ready/src/site.dart';
import 'package:agent_ready/src/url.dart';

const String _usage = '''
AgentReady compliance checker (agentready.org spec v2.0).

Usage:
    check.sh dist <build-dir> [options]   # pre-commit, CI: build output
    check.sh url <base-url> [options]     # after a deploy: the live site

Options:
    --act            also check the act stage (OpenAPI, MCP, auth)
    --min-text N     least visible characters per page (default 100)
    --max-pages N    url: most pages to get (default 40; dist checks all)
    --timeout S      url: seconds for one request (default 8)
    --budget S       url: seconds for all requests (default 45)

Prints `PASS|FAIL|SKIP AR-XXX-NN <message>` per check.
Exit codes: 0 all pass, 1 any FAIL, 2 bad usage, 3 network gave no verdict.
''';

/// Each check, and the id its line has when the network fails.
const List<(String, Future<void> Function(Context))> _checks = [
  ('AR-FIND-01', checkRobots),
  ('AR-FIND-01', checkAgentAccess),
  ('AR-FIND-03', checkSitemap),
  ('AR-FIND-04', checkCatalog),
  ('AR-READ-01', checkPages),
  ('AR-READ-02', checkStatusCodes),
  ('AR-READ-03', checkHomepage),
  ('AR-READ-06', checkDiscoveryLinks),
  ('AR-READ-07', checkLlms),
  ('AR-FIND-02', skipManual),
  ('AR-ACT-10', runAct),
];

class _Args {
  /// Throws a [FormatException] on bad usage.
  _Args(List<String> args) {
    final words = <String>[];
    final rest = args.iterator;
    while (rest.moveNext()) {
      final word = rest.current;
      if (!word.startsWith('-')) {
        words.add(word);
        continue;
      }
      if (word == '--act') {
        act = true;
        continue;
      }
      final at = word.indexOf('=');
      final name = at < 0 ? word : word.substring(0, at);
      if (at < 0 && !rest.moveNext()) {
        throw FormatException('$name needs a value');
      }
      _set(name, at < 0 ? rest.current : word.substring(at + 1));
    }
    if (words.length != 2 || (words.first != 'dist' && words.first != 'url')) {
      throw const FormatException(
        'expected: dist <build-dir> | url <base-url>',
      );
    }
    live = words.first == 'url';
    target = words.last;
    if (!live && (timeout ?? budget) != null) {
      throw const FormatException('--timeout and --budget are for url');
    }
  }

  late final bool live;
  late final String target;
  bool act = false;
  int minText = 100;
  int maxPages = 40;
  Duration? timeout;
  Duration? budget;

  void _set(String name, String value) {
    switch (name) {
      case '--min-text':
        minText = int.parse(value);
      case '--max-pages':
        maxPages = int.parse(value);
      case '--timeout':
        timeout = _seconds(value);
      case '--budget':
        budget = _seconds(value);
      default:
        throw FormatException('unknown option $name');
    }
  }

  static Duration _seconds(String value) =>
      Duration(microseconds: (double.parse(value) * 1e6).round());
}

/// The command: 0 all pass, 1 any FAIL, 2 bad usage, 3 no verdict.
Future<int> runAgentReady(
  List<String> args, {
  StringSink? out,
  StringSink? err,
}) async {
  final (say, warn) = (out ?? stdout, err ?? stderr);
  if (args.contains('-h') || args.contains('--help')) {
    say.write(_usage);
    return 0;
  }
  final _Args options;
  try {
    options = _Args(args);
  } on FormatException catch (error) {
    warn.writeln('agent_ready: ${error.message}\n\n$_usage');
    return 2;
  }
  final target = options.target;
  if (!options.live) {
    if (!FileSystemEntity.isDirectorySync(target)) {
      warn.writeln('agent_ready: not a directory: $target');
      return 2;
    }
    return await _run(DirSite(target), options, say);
  }
  final url = SplitUrl(target);
  if ((url.scheme != 'http' && url.scheme != 'https') || url.host.isEmpty) {
    warn.writeln('agent_ready: not an http(s) URL: $target');
    return 2;
  }
  final site = HttpSite(
    target,
    timeout: options.timeout ?? const Duration(seconds: 8),
    budget: options.budget ?? const Duration(seconds: 45),
  );
  try {
    return await _run(site, options, say);
  } finally {
    site.close();
  }
}

Future<int> _run(Site site, _Args options, StringSink out) async {
  final report = Report(out);
  final context = Context(
    site,
    report,
    minText: options.minText,
    maxPages: options.maxPages,
    act: options.act,
  );
  try {
    await site.get(home);
  } on Undeterminable catch (error) {
    report.skip(
      'AR-FIND-01',
      'undeterminable (network): homepage unreachable: $error',
    );
    return 3;
  }
  for (final (id, check) in _checks) {
    await report.guard(id, () => check(context));
  }
  return report.exitCode;
}

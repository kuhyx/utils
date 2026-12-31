import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/cli.dart';
import 'package:repo_contract/src/files.dart';
import 'package:repo_contract/src/isolate.dart';
import 'package:repo_contract/src/repo_config.dart';
import 'package:repo_contract/src/utils_root.dart';
import 'package:repo_contract/src/web.dart';

const int _undeterminable = 3;
const int _tail = 40;

const Command _command = Command(
  'check_agent_ready',
  "Fails when the repo's website does not pass agent_ready/check.sh.",
  flags: {
    '--strict': 'a site that cannot be reached fails',
    '--install': "run the repo's install first",
  },
  options: {'--repo': 'the repo; the current folder by default'},
);

/// One run of the gate: what it started, and the copy it builds in.
class _Run {
  _Run(this.settings, this.repo, this.strict, this.err);

  final AgentReady settings;
  final PythonPath repo;
  final bool strict;
  final StringSink err;
  Process? _child;
  Directory? _copy;

  /// Stops the child and deletes the copy.
  void stop() {
    _child?.kill(ProcessSignal.sigkill);
    // What the child had started may still write there.
    for (var tries = 5; tries > 0 && (_copy?.existsSync() ?? false); tries--) {
      try {
        _copy!.deleteSync(recursive: true);
      } on FileSystemException {
        sleep(const Duration(milliseconds: 50));
      }
    }
  }

  /// Runs [command] in [folder] quietly; what it said last shows on failure.
  ///
  /// The copy links to the node_modules of the repo. pnpm checks them before
  /// `pnpm run`, finds another folder than it installed for, and installs again
  /// through that link: the repo is left with links into the deleted copy, and
  /// its next build fails. So that check is off.
  Future<bool> step(PythonPath folder, String label, String command) async {
    final child = _child = await Process.start(
      'bash',
      ['-c', command],
      workingDirectory: folder.text,
      environment: {'pnpm_config_verify_deps_before_run': 'false'},
    );
    await child.stdin.close();
    const decoder = Utf8Decoder(allowMalformed: true);
    final said = await Future.wait([
      child.stdout.transform(decoder).join(),
      child.stderr.transform(decoder).join(),
    ]);
    final code = await child.exitCode;
    if (code == 0) return true;
    final lines = pythonSplitLines(said.join());
    final from = lines.length > _tail ? lines.length - _tail : 0;
    err
      ..writeln(lines.skip(from).join('\n'))
      ..writeln('agent-ready: $label failed (exit $code): $command');
    if (pathExists(folder / 'package.json') &&
        !pathExists(folder / 'node_modules')) {
      err.writeln(
        'agent-ready: node_modules is missing here (a new clone or worktree): '
        "run the repo's install, e.g. `pnpm install --frozen-lockfile`",
      );
    }
    return false;
  }

  Future<int> checker(String target) async {
    final child = _child = await Process.start('bash', [
      (utilsRoot / 'agent_ready/check.sh').text,
      settings.mode,
      target,
      if (settings.act) '--act',
    ], mode: ProcessStartMode.inheritStdio);
    final code = await child.exitCode;
    if (code != _undeterminable || strict) return code;
    err.writeln(
      'agent-ready: DEGRADED: ${settings.target} unreachable, passing locally; '
      'CI (--strict) is the authority',
    );
    return 0;
  }

  Future<int> check({required bool install}) async {
    if (settings.mode == 'url') return await checker(settings.target);
    final AgentReady(install: first, :build, :target) = settings;
    if (install && first != null && first.isNotEmpty) {
      if (!await step(repo, 'install', first)) return 1;
    }
    if (build == null || build.isEmpty) return await checker('$repo/$target');
    final top = _copy = Directory.systemTemp.createTempSync('agent-ready-');
    final copy = PythonPath(top.path) / repo.name;
    Directory(copy.text).createSync();
    await populate(repo, copy);
    if (!await step(copy, 'build', build)) return 1;
    return await checker((copy / target).text);
  }
}

/// The gate: 0 pass, no site or skipped; 1 fail; 2 wrong settings; 3 the site
/// cannot be reached, only with `--strict`.
///
/// Without `--strict` a site that cannot be reached passes with a warning: an
/// offline commit must go through.
Future<int> runAgentReadyGate(
  List<String> args, {
  StringSink? out,
  StringSink? err,
}) async {
  final (say, warn) = (out ?? stdout, err ?? stderr);
  final (given, code) = _command.read(args, say, warn);
  if (given == null) return code;
  final repo = fullPath(given.values['--repo']);
  final AgentReady? settings;
  final bool undeclared;
  try {
    settings = loadAgentReady(repo);
    undeclared = settings == null && detectAgentReady(repo) != null;
  } on ConfigError catch (error) {
    warn.writeln('agent-ready: $configName: ${error.message}');
    return 2;
  }
  if (settings == null) {
    if (!undeclared) {
      say.writeln('agent-ready: no website in this repo');
      return 0;
    }
    warn.writeln(
      'agent-ready: web build detected but $configName has no '
      '[$agentReadyTable]; run '
      '~/src/utils/scripts/install_repo_contract_gate.sh',
    );
    return 1;
  }
  if (settings.mode == 'skip') {
    say.writeln('agent-ready: skipped: ${settings.target}');
    return 0;
  }
  final run = _Run(settings, repo, given.on.contains('--strict'), warn);
  // fit.sh stops a slow run: the copy goes first.
  final signals = [
    for (final (signal, code) in [
      (ProcessSignal.sigterm, 143),
      (ProcessSignal.sigint, 130),
    ])
      signal.watch().listen((_) {
        run.stop();
        exit(code);
      }),
  ];
  try {
    return await run.check(install: given.on.contains('--install'));
  } on ProcessException catch (error) {
    warn.writeln('agent-ready: $error');
    return 1;
  } finally {
    run.stop();
    for (final signal in signals) {
      unawaited(signal.cancel());
    }
  }
}

/// The commands of guardctl.
library;

import 'dart:io';

import 'package:guard_lib/src/conf.dart';
import 'package:guard_lib/src/file_guard.dart' as file;
import 'package:guard_lib/src/locks.dart';
import 'package:guard_lib/src/package_block.dart' as block;
import 'package:guard_lib/src/tools.dart';
import 'package:guard_lib/src/unlock.dart' as file;
import 'package:guard_lib/src/verify.dart';

const String _usage = '''
Usage: guardctl <primitive> <subcommand> [args...]

Primitives:
  file-guard install <name> --target <path> [--canonical <path>] [--bind-mount] [--plugin <script>] [--also-watch <path>]...
  file-guard enforce <name>
  file-guard unlock <name>
  file-guard uninstall <name> [--keep-canonical]
  file-guard status <name>
  file-guard canonical-path <name>
  file-guard bind-mount <name>

  package-block start <name> --package <pkg> --lock-file <path> --days <N>
  package-block check <name>
  package-block status <name>
  package-block end <name>''';

typedef _Command = Future<void> Function(String name, List<String> options);

final Map<String, _Command> _fileGuard = {
  'install': file.install,
  'enforce': (name, _) => file.enforce(name),
  'unlock': (name, _) => file.unlock(name),
  'pacman-unlock': (name, _) => file.pacmanUnlock(name),
  'pacman-relock': (name, _) => file.pacmanRelock(name),
  'sync': (name, _) => file.syncCopy(name),
  'uninstall': file.uninstall,
  'status': (name, _) => file.status(name),
  'canonical-path': (name, _) async {
    await say((await loadGuard(name)).canonical);
  },
  'bind-mount': (name, _) async {
    await requireRoot();
    await mountReadOnly(await loadGuard(name));
  },
};

final Map<String, _Command> _packageBlock = {
  'start': block.start,
  'check': (name, _) => block.check(name),
  'status': (name, _) => block.blockStatus(name),
  'end': (name, _) => block.end(name),
};

Future<void> _call(
  String primitive,
  Map<String, _Command> commands,
  List<String> args,
) async {
  final expected = '(expected ${commands.keys.join('|')})';
  if (args.isEmpty) await die('$primitive: no subcommand $expected');
  final command = commands[args.first];
  if (command == null) {
    await die("$primitive: unknown subcommand '${args.first}' $expected");
  }
  if (args.length == 1) await die('instance name is required');
  await command(args[1], args.sublist(2));
}

Future<void> _run(List<String> args) async {
  if (args.isEmpty) {
    await say(_usage);
    throw const Stop(1);
  }
  final rest = args.sublist(1);
  switch (args.first) {
    case 'file-guard':
      await _call('file-guard', _fileGuard, rest);
    case 'package-block':
      await _call('package-block', _packageBlock, rest);
    case 'verify-stage1' when rest.length == 1:
      await verifyStage1(rest.single);
    case '-h' || '--help':
      await say(_usage);
    case final other:
      await say(_usage);
      await die("unknown primitive '$other'");
  }
}

/// Runs guardctl with [args] and gives its exit code.
Future<int> runGuardctl(List<String> args) async {
  try {
    await _run(args);
    return 0;
  } on Stop catch (stop) {
    return stop.code;
  } on FileSystemException catch (error) {
    await warn(
      'guardctl: error: ${error.message}: ${error.path ?? ''} '
      '(${error.osError?.message ?? 'no reason given'})',
    );
    return 1;
  }
}

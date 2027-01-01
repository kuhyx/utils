/// Where guard-lib keeps its files, and how it reads them.
library;

import 'dart:ffi';
import 'dart:io';

import 'package:guard_lib/src/tools.dart';

String _or(String key, String otherwise) {
  final value = Platform.environment[key] ?? '';
  return value.isEmpty ? otherwise : value;
}

/// The folder of the conf files and the kept copies.
final String confHome = _or('GUARD_LIB_CONF_DIR', '/etc/guard-lib');

/// The folder with one conf file per guarded file.
final String targetsHome = '$confHome/targets';

/// The folder with one conf file per blocked package.
final String blocksHome = '$confHome/blocks';

/// The program that a pacman hook calls.
final String guardctl = _or('GUARD_LIB_BIN', '/usr/local/bin/guardctl');

/// The folder of the systemd units.
final String systemdHome = _or('GUARD_LIB_SYSTEMD_DIR', '/etc/systemd/system');

/// The folder of the pacman hooks.
final String hooksHome = _or(
  'GUARD_LIB_PACMAN_HOOKS_DIR',
  '/etc/pacman.d/hooks',
);

/// common.sh, which the plugins take their functions from. The launcher says
/// where it is.
final String commonShell =
    '${_or('GUARD_LIB_HOME', '/usr/local/lib/guard-lib')}/common.sh';

final String _log = _or('GUARD_LIB_LOG', '/var/log/guard-lib.log');

/// Writes [line] to the log. A log that cannot be written stops nothing.
void log(String line) {
  try {
    makeFolder(folderOf(_log));
    File(_log).writeAsStringSync('${_now()} $line\n', mode: FileMode.append);
  } on FileSystemException {
    return;
  }
}

/// The time as `date -Is` writes it.
String _now() {
  final now = DateTime.now();
  String two(int value) => '$value'.padLeft(2, '0');
  final offset = now.timeZoneOffset.inMinutes;
  final ahead = offset < 0 ? '-' : '+';
  return '${now.year}-${two(now.month)}-${two(now.day)}T'
      '${two(now.hour)}:${two(now.minute)}:${two(now.second)}'
      '$ahead${two(offset.abs() ~/ 60)}:${two(offset.abs() % 60)}';
}

/// Ends the program unless it runs as root.
Future<void> requireRoot() async {
  final user = DynamicLibrary.process()
      .lookupFunction<Uint32 Function(), int Function()>('geteuid');
  if (user() != 0) await die('must be run as root');
}

final RegExp _plain = RegExp(r'^[A-Za-z0-9._-]+$');

/// Ends the program when [name] cannot be the name of an instance.
Future<void> requireName(String name) async {
  if (name.isEmpty) await die('instance name is required');
  if (!_plain.hasMatch(name) || name.contains('\n')) {
    await die("instance name '$name' has invalid characters");
  }
}

/// The conf file of the guarded file [name].
String targetConf(String name) => '$targetsHome/$name.conf';

/// The conf file of the blocked package [name].
String blockConf(String name) => '$blocksHome/$name.conf';

/// One guarded file.
typedef Guard = ({
  String name,
  String target,
  String canonical,
  bool bindMount,
  String bindMountWord,
  String plugin,
  String alsoWatch,
});

/// One blocked package.
typedef Block = ({
  String name,
  String package,
  String lockFile,
  String fileGuard,
});

/// A conf file is bash, so bash reads it. What it says itself goes to stderr.
const String _read = r'''
set -euo pipefail
conf="$1"
shift
guard_lib_keys=("$@")
for key in "${guard_lib_keys[@]}"; do printf -v "$key" ''; done
if [[ " $* " == *" BIND_MOUNT "* ]]; then BIND_MOUNT=no; fi
source "$conf" >&2
for key in "${guard_lib_keys[@]}"; do printf '%s\0' "${!key}"; done
''';

Future<Map<String, String>> _values(String conf, List<String> keys) async {
  final read = await ask('bash', ['-c', _read, 'guardctl', conf, ...keys]);
  if (read.code != 0) throw Stop(read.code);
  final values = read.text.split('\x00');
  return {for (final (i, key) in keys.indexed) key: values[i]};
}

/// Reads the conf file of the guarded file [name]. A name that is not there is
/// an error: to do nothing would be a guard that is silently gone.
Future<Guard> loadGuard(String name) async {
  final conf = targetConf(name);
  if (!FileSystemEntity.isFileSync(conf)) {
    await die('no such file-guard instance: $name (missing $conf)');
  }
  final values = await _values(conf, [
    'TARGET',
    'CANONICAL',
    'BIND_MOUNT',
    'PLUGIN',
    'ALSO_WATCH',
  ]);
  if (values['TARGET']!.isEmpty) await die('$conf did not set TARGET');
  final canonical = values['CANONICAL']!;
  return (
    name: name,
    target: values['TARGET']!,
    canonical: canonical.isEmpty ? '$confHome/canonical/$name' : canonical,
    bindMount: values['BIND_MOUNT'] == 'yes',
    bindMountWord: values['BIND_MOUNT']!,
    plugin: values['PLUGIN']!,
    alsoWatch: values['ALSO_WATCH']!,
  );
}

/// Reads the conf file of the blocked package [name].
Future<Block> loadBlock(String name) async {
  final conf = blockConf(name);
  if (!FileSystemEntity.isFileSync(conf)) {
    await die('no such package-block instance: $name (missing $conf)');
  }
  final values = await _values(conf, [
    'PACKAGE',
    'LOCK_FILE',
    'FILE_GUARD_NAME',
  ]);
  if (values['PACKAGE']!.isEmpty) await die('$conf did not set PACKAGE');
  if (values['LOCK_FILE']!.isEmpty) await die('$conf did not set LOCK_FILE');
  return (
    name: name,
    package: values['PACKAGE']!,
    lockFile: values['LOCK_FILE']!,
    fileGuard: values['FILE_GUARD_NAME']!,
  );
}

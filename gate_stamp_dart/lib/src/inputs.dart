import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:gate_stamp/src/shell.dart';
import 'package:gate_stamp/src/store.dart';

const String _inputs = '.gate-inputs';

/// The key of what [hook] reads, by its line in `.gate-inputs`, or null when
/// it has none: then it always runs.
///
///     hook-id: pathspec [pathspec...]
///
/// A pathspec is one of this repo, a path inside another repo (`/...`, `~/...`),
/// whose uncommitted changes count too, or `!path`, which drops a file or
/// folder that every commit rewrites. The config and `.gate-inputs` are always
/// in the key. The shell twin makes the same key, as both share `gate-green`.
String? inputKey(String hook) {
  final file = '${mustGit(['rev-parse', '--show-toplevel'])}/$_inputs';
  final line = recordLines(
    file,
  ).where((line) => line.startsWith('$hook:')).firstOrNull;
  if (line == null) return null;
  final here = ['.pre-commit-config.yaml', _inputs];
  final dropped = <String>[];
  final bytes = BytesBuilder(copy: false);
  for (final word in line.substring(hook.length + 1).split(RegExp(r'[ \t]+'))) {
    if (word.isEmpty) continue;
    final spec = word.startsWith('~')
        ? '${Platform.environment['HOME'] ?? ''}${word.substring(1)}'
        : word;
    if (spec.startsWith('!')) {
      final path = spec.substring(1);
      dropped.add(
        path.endsWith('/') ? path.substring(0, path.length - 1) : path,
      );
    } else if (spec.startsWith('/')) {
      bytes.add(utf8.encode('ext $spec\n'));
      for (final command in const [
        ['ls-tree', '-r', 'HEAD'],
        ['diff', 'HEAD'],
        ['ls-files', '--others', '--exclude-standard'],
      ]) {
        bytes.add(_allOf(['-C', spec, ...command, '--', '.']));
      }
    } else {
      here.add(spec);
    }
  }
  final tree = Process.runSync('git', [
    'ls-tree', '-r', 'HEAD', '--', ...here, //
  ], stdoutEncoding: latin1);
  if (tree.exitCode != 0) {
    stderr.write(tree.stderr);
    throw Stop(tree.exitCode);
  }
  // The output is taken as bytes, so a path to drop is too.
  final drop = [for (final path in dropped) latin1.decode(utf8.encode(path))];
  for (final entry in const LineSplitter().convert(tree.stdout as String)) {
    final path = entry.split('\t').elementAtOrNull(1) ?? '';
    if (drop.any((out) => path == out || path.startsWith('$out/'))) continue;
    bytes.add(latin1.encode('$entry\n'));
  }
  return sha256.convert(bytes.takeBytes()).toString();
}

/// Both streams of git in the order in which it writes them. Its errors are
/// part of a key as well: a repo that is gone is a state of its own.
List<int> _allOf(List<String> args) =>
    Process.runSync('sh', [
          '-c', r'exec git "$@" 2>&1', 'sh', ...args, //
        ], stdoutEncoding: null).stdout
        as List<int>;

/// Whether [hook] has passed on [key].
bool isGreen(String hook, String key) =>
    recordLines(recordPath('gate-green')).contains('$hook $key');

/// Notes that [hook] passed on [key], in place of its older key.
Future<void> recordGreen(String hook, String key) async {
  final path = recordPath('gate-green');
  final lock = await RecordLock.of(path);
  replaceRecord(path, [
    ...recordLines(path).where((line) => !line.startsWith('$hook ')),
    '$hook $key',
  ]);
  lock.release();
}

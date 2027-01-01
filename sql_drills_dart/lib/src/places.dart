import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:python_compat/python_compat.dart';
import 'package:sql_drills/src/errors.dart';

final Random _random = Random.secure();

/// Random lower-case hex digits, for a name that is used once.
String randomHex(int bytes) => [
  for (var at = 0; at < bytes; at++)
    _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
].join();

/// The folders of this package for the user of [environment].
final class Places {
  /// The folders for the variables of [environment].
  const Places(this.environment);

  /// The variables that say where things are.
  final Map<String, String> environment;

  /// The home of the user.
  String get home => environment['HOME'] ?? '';

  /// `$SQL_DRILLS_DATA`, or the folder in the home.
  String get data => _set('SQL_DRILLS_DATA') ?? '$home/.local/share/sql_drills';

  /// The drills that were made up on this PC.
  String get generated => '$data/drills';

  /// Holds the root password: never in git, never next to the drills.
  String get config => _set('SQL_DRILLS_CONFIG') ?? '$home/.config/sql_drills';

  String? _set(String name) {
    final value = environment[name] ?? '';
    return value.isEmpty ? null : value;
  }

  /// The root password of MySQL: random, and only this user can read it.
  ///
  /// Root of the container once had none, so a shell in it owned every
  /// database. The file is there whole or not at all: a hard link puts it in
  /// its place, and fails if another process was first.
  String rootPassword() {
    final file = File('$config/root_password');
    if (!file.existsSync()) _makePassword(file);
    final text = pythonReadText(file.path);
    if (text == null) throw EngineError('cannot read ${file.path}');
    return pythonStrip(text);
  }

  void _makePassword(File file) {
    _run('mkdir', ['-p', '-m', '700', config]);
    final draft = File('$config/.root_password.${randomHex(4)}')
      ..createSync(exclusive: true);
    try {
      _run('chmod', ['600', draft.path]);
      final bytes = [for (var at = 0; at < 24; at++) _random.nextInt(256)];
      draft.writeAsStringSync('${base64Url.encode(bytes)}\n');
      Process.runSync('/usr/bin/ln', ['-T', draft.path, file.path]);
    } finally {
      draft.deleteSync();
    }
  }

  void _run(String program, List<String> args) {
    final done = Process.runSync('/usr/bin/$program', args);
    if (done.exitCode == 0) return;
    throw EngineError('cannot keep the password: ${'${done.stderr}'.trim()}');
  }
}

import 'dart:convert';
import 'dart:io';

import 'package:utils_scripts/src/shell.dart';

const String _project = 'kuhy-syncs';

/// The name that people see, and the package: it must be the `applicationId`
/// of the app. todo is `dev.kuhy`, the others are `com.kuhy`.
const Map<String, String> _apps = {
  'todo': 'dev.kuhy.todo',
  'workout_app': 'com.kuhy.workout_app',
  'diet_guard_app': 'com.kuhy.diet_guard_app',
  'home_inventory': 'com.kuhy.home_inventory',
  'wake_alarm_sync': 'com.kuhy.wake_alarm_sync',
};

/// Puts every Android app of kuhy in the Firebase project, each with the
/// fingerprints of both signing keys.
///
/// Google sign-in fails without naming the reason when the package or the
/// fingerprint does not match the APK. The release key signs what CI makes and
/// the debug key what this PC builds, so every app needs both. What is there
/// already stays, so this may run again. `--dry-run` changes nothing.
Future<int> runProvisionFirebaseAndroid(List<String> args) async {
  for (final arg in args) {
    if (arg == '-h' || arg == '--help') {
      stdout.writeln('''
Usage: provision_firebase_android.sh [--dry-run]
  Registers the Android apps and their SHA-1s in $_project.
  Run 'firebase login' first.''');
      return 0;
    }
    if (arg != '--dry-run') fail('Unknown option: $arg');
  }
  final dryRun = args.isNotEmpty;
  // Read from the keystores: a fingerprint that was pasted grows old.
  final debug = _sha1Of(
    '$home/.android/debug.keystore',
    alias: 'androiddebugkey',
    password: 'android',
  );
  // No repo holds the password, but each app has a copy of it here.
  final file = File('$home/src/home_inventory/android/key.properties');
  if (!file.existsSync()) {
    fail(
      'Error: ${file.path} not found; needed for the release keystore password',
    );
  }
  final properties = file.readAsLinesSync();
  String property(String name) => properties
      .where((line) => line.startsWith('$name='))
      .map((line) => line.substring(name.length + 1))
      .join('\n');
  final release = _sha1Of(
    '$home/.android/release/kuhy-release.jks',
    alias: property('keyAlias'),
    password: property('storePassword'),
  );
  stdout
    ..writeln('Project:  $_project')
    ..writeln('release:  $release')
    ..writeln('debug:    $debug')
    ..writeln();
  if (!dryRun) _requireLogin();
  for (final MapEntry(key: name, value: package) in _apps.entries) {
    stdout.writeln('$name ($package)');
    final id = await _ensureApp(name, package, dryRun: dryRun);
    stdout.writeln('    appId: ${id ?? 'WOULD-CREATE'}');
    await _ensureSha(id, release, 'release', dryRun: dryRun);
    await _ensureSha(id, debug, 'debug', dryRun: dryRun);
  }
  stdout.writeln('''

Done. Next: enable Google sign-in, then read the Web client id with
  firebase apps:sdkconfig WEB --project $_project''');
  return 0;
}

String _sha1Of(
  String keystore, {
  required String alias,
  required String password,
}) {
  if (!File(keystore).existsSync()) {
    fail('Error: keystore not found: $keystore');
  }
  final said = ask('keytool', [
    '-list', '-v', '-keystore', keystore, '-alias', alias, //
    '-storepass', password,
  ]).out;
  return RegExp('SHA1: ?(.*)').firstMatch(said)?.group(1) ??
      fail("Error: no SHA1 for alias '$alias' in $keystore");
}

void _requireLogin() {
  final said = Process.runSync('firebase', ['login:list']);
  if ('${said.stdout}${said.stderr}'.toLowerCase().contains('logged in')) {
    return;
  }
  fail(
    'Error: not logged in. Run: firebase login\n'
    '       (browser flow -- this script cannot do it for you)',
  );
}

/// The id of the app with [package], or null when there is none. The JSON form
/// is read, as the table for people has the name and not the package. A list
/// that fails is no answer: the app may be there.
String? _appId(String package) {
  final answer = ask('firebase', [
    'apps:list', 'ANDROID', '--project', _project, '--json', //
  ]);
  if (answer.code == 0) {
    try {
      final apps = (jsonDecode(answer.out) as Map<String, Object?>)['result'];
      return (apps as List<Object?>? ?? [])
          .cast<Map<String, Object?>>()
          .where((app) => app['packageName'] == package)
          .map((app) => app['appId'] as String?)
          .firstOrNull;
    } on FormatException {
      // It is no list, as below.
    }
  }
  fail('    Error: could not list the apps');
}

/// The id of the app, which is made when it is not there; null for a dry run
/// that would make it.
Future<String?> _ensureApp(
  String name,
  String package, {
  required bool dryRun,
}) async {
  final there = _appId(package);
  if (there != null || dryRun) return there;
  // The list tells whether it worked.
  await run([
    'firebase', 'apps:create', 'ANDROID', name, //
    '--package-name', package, '--project', _project,
  ], words: Words.asErrors);
  return _appId(package) ?? fail('    Error: could not resolve an appId');
}

/// Adds a fingerprint to the app unless it has it.
Future<void> _ensureSha(
  String? id,
  String sha,
  String key, {
  required bool dryRun,
}) async {
  if (id != null) {
    final list = ask('firebase', [
      'apps:android:sha:list', id, '--project', _project, '--json', //
    ]);
    // Firebase gives a fingerprint in small letters and without colons.
    final plain = sha.replaceAll(':', '').toLowerCase();
    final there = list.out.replaceAll('\n', '').toLowerCase().contains(plain);
    if (list.code == 0 && there) {
      stdout.writeln('    $key SHA-1 already present');
      return;
    }
  }
  if (dryRun || id == null) {
    stdout.writeln('    would add $key SHA-1');
    return;
  }
  final code = await run([
    'firebase', 'apps:android:sha:create', id, sha, '--project', _project, //
  ], words: Words.errorsOnly);
  if (code != 0) throw Stop(code);
  stdout.writeln('    added $key SHA-1');
}

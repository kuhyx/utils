import 'dart:convert';
import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:freedays/day_pool.dart';
import 'package:sickdays/sickdays.dart';
import 'package:test/test.dart';

/// Two pools in one temporary folder, so that no test touches the real ones.
class Home {
  Home([Directory? folder])
    : folder = folder ?? Directory.systemTemp.createTempSync('sickdays') {
    if (folder == null) {
      addTearDown(() => this.folder.deleteSync(recursive: true));
    }
  }

  final Directory folder;

  /// What the library warned about.
  final List<String> warnings = [];

  /// The time on the clock of the tests.
  DateTime now = DateTime(2026, 10, 20, 12);

  late final DayPool free = DayPool(
    app: 'freedays',
    kind: 'free-day',
    fileName: 'free_days.json',
    directory: Directory('${folder.path}/free'),
    log: warnings.add,
  );

  late final SickDays days = SickDays(
    directory: Directory('${folder.path}/sick'),
    clock: () => now,
    log: warnings.add,
    isFreeDay: (day) async => switch ((await free.read())['$day']) {
      final record? => hasState(record, 'free'),
      null => false,
    },
  );

  File get poolFile => days.pool.file('sick_days.json');

  void writePool(String text) => poolFile
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  /// The signed lines of the trail.
  List<Map<String, Object?>> get trail => [
    if (days.pool.file('audit.jsonl').existsSync())
      for (final line in days.pool.file('audit.jsonl').readAsLinesSync())
        jsonDecode(line) as Map<String, Object?>,
  ];

  Future<(int, String, String)> run(
    List<String> arguments, {
    Future<int> Function()? openWindow,
  }) async {
    final (out, err) = (StringBuffer(), StringBuffer());
    final code = await runCli(
      arguments,
      days,
      out: out,
      err: err,
      openWindow: openWindow ?? () => fail('no window here'),
    );
    return (code, '$out', '$err');
  }
}

/// A server in memory.
class MemoryRemote implements RemoteStore {
  final Map<String, String> files = {};

  @override
  Future<List<String>> listDirectory(String path) async => {
    for (final name in files.keys)
      if (name.startsWith('$path/'))
        name.substring(path.length + 1).split('/').first,
  }.toList();

  @override
  Future<String?> getFileText(String path) async => files[path];

  @override
  Future<void> putFileText(
    String path,
    String text, {
    required String message,
  }) async => files[path] = text;

  @override
  Future<void> deleteFile(String path, {String message = ''}) async =>
      files.remove(path);

  @override
  Future<bool> canAccessRemote() async => true;

  @override
  void close() {}
}

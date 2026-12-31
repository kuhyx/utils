import 'dart:convert';
import 'dart:io';

import 'io_store.dart';
import 'log.dart';
import 'store.dart';

/// Reads a [Log] from [file]; empty when it is missing or broken, so that a
/// half-written file cannot stop a program.
Future<Log> readLog(File file) async {
  try {
    return logFromJson(utf8.decode(await file.readAsBytes()));
  } on PathNotFoundException {
    return {};
  } on FormatException {
    return {};
  } on TypeError {
    return {};
  }
}

/// Writes [log] to [file] atomically.
Future<void> writeLog(File file, Log log) =>
    FileLogPersistence(file).write(logToJson(log));

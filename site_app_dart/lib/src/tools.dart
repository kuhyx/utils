import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:site_app/src/files.dart';

/// What a program said: its exit code, its output and its errors.
typedef Said = ({int code, List<int> bytes, String errors});

/// Runs [program] and takes in what it says. [input] goes to it.
///
/// [environment] is the whole of it, or that of this program when left out.
Future<Said> ask(
  String program,
  List<String> arguments, {
  List<int>? input,
  String? folder,
  Map<String, String>? environment,
}) async {
  final Process process;
  try {
    process = await Process.start(
      program,
      arguments,
      workingDirectory: folder,
      environment: environment,
      includeParentEnvironment: environment == null,
    );
  } on ProcessException catch (error) {
    throw Refused('$program cannot start: ${error.message}');
  }
  final bytes = process.stdout.fold(
    BytesBuilder(copy: false),
    (all, part) => all..add(part),
  );
  final errors = process.stderr.fold(
    BytesBuilder(copy: false),
    (all, part) => all..add(part),
  );
  try {
    if (input != null) process.stdin.add(input);
    await process.stdin.close();
  } on IOException {
    // It ended without reading all: its exit code says the rest.
  }
  return (
    code: await process.exitCode,
    bytes: (await bytes).takeBytes(),
    errors: utf8.decode((await errors).takeBytes(), allowMalformed: true),
  );
}

/// The output of [said] as text.
String textOf(Said said) => utf8.decode(said.bytes, allowMalformed: true);

/// The last [count] letters of [text].
String tail(String text, int count) =>
    text.length > count ? text.substring(text.length - count) : text;

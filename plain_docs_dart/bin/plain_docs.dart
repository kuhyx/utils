import 'dart:io';

import 'package:plain_docs/plain_docs.dart';

Future<void> main(List<String> args) async => exitCode = await runPlainDocs(
  args,
  Platform.environment,
  out: stdout.writeln,
  err: stderr.writeln,
);

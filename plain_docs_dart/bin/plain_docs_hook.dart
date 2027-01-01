import 'dart:convert';
import 'dart:io';

import 'package:plain_docs/plain_docs.dart';

Future<void> main(List<String> args) async => exitCode = await runHook(
  await stdin.transform(const Utf8Decoder(allowMalformed: true)).join(),
  Platform.environment,
  rewake: args.contains('--rewake'),
  out: stdout.writeln,
  err: stderr.writeln,
);

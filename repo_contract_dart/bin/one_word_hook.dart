import 'dart:io';

import 'package:repo_contract/repo_contract.dart';

Future<void> main() async => exitCode = runOneWordHook(
  await stdin.expand((part) => part).toList(),
  stderr,
);

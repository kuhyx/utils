import 'dart:io';

import 'package:app_errors/app_errors.dart';

Future<void> main(List<String> arguments) async {
  exitCode = await runIngestCommand(arguments);
}

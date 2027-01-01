import 'dart:io';

import 'package:site_app/site_app.dart';

Future<void> main(List<String> arguments) async {
  cleanUpOnSignals();
  final code = await runSiteApp(arguments);
  await Future.wait([stdout.flush(), stderr.flush()]);
  exit(code);
}

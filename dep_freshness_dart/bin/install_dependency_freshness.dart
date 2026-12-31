import 'dart:io';

import 'package:dep_freshness/dep_freshness.dart';

Future<void> main(List<String> args) async => exitCode = await runInstaller(
  args,
  templates: Platform.environment['DEP_FRESHNESS_TEMPLATES']!,
);

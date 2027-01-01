import 'dart:io';

import 'package:wcag/wcag.dart';

Future<void> main(List<String> args) async => exit(await runWcagGate(args));

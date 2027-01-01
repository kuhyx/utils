import 'dart:io';

import 'package:utils_scripts/utils_scripts.dart';

Future<void> main(List<String> args) async =>
    exitCode = await orStop(() => runProvisionFirebaseAndroid(args));

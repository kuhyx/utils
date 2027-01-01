import 'dart:io';

import 'package:vmbox/vmbox.dart';

Future<void> main(List<String> args) async => exit(await runVm(args));

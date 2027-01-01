import 'dart:io';

import 'package:flutter_web_drive/flutter_web_drive.dart';

Future<void> main(List<String> arguments) async {
  var code = 0;
  if (arguments case ['mcp']) {
    await serveMcp(stdin, stdout.writeln);
  } else {
    code = await runFlutterWebDrive(arguments, out: stdout, err: stderr);
  }
  await Future.wait([stdout.flush(), stderr.flush()]);
  exit(code);
}

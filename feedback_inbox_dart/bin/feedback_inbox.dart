import 'dart:io';

import 'package:feedback_inbox/feedback_inbox.dart';

Future<void> main(List<String> arguments) async {
  exitCode = await runInbox(arguments);
}

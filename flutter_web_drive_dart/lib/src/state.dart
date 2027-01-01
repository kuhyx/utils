import 'dart:convert';
import 'dart:io';

import 'package:flutter_web_drive/src/errors.dart';
import 'package:python_compat/python_compat.dart';

/// `$FWD_ARTEFACTS`, or ~/data/claude-scratch/e2e. Never /tmp: it is wiped.
PythonPath artefactRoot(Map<String, String> environment) {
  final set = environment['FWD_ARTEFACTS'] ?? '';
  if (set.isNotEmpty) return PythonPath(set);
  return PythonPath(environment['HOME'] ?? '/') / 'data/claude-scratch/e2e';
}

/// A time for file names that sort by it: `20270101-041500-123`.
String stamp(DateTime now) {
  String two(int part) => '$part'.padLeft(2, '0');
  return '${now.year}${two(now.month)}${two(now.day)}'
      '-${two(now.hour)}${two(now.minute)}${two(now.second)}'
      '-${'${now.millisecond}'.padLeft(3, '0')}';
}

/// What `start` launched, so that later verbs find the same browser.
typedef DriveState = ({String unit, int cdpPort, String url, String profile});

File _file(PythonPath root, String app) =>
    File((root / app / 'state.json').text);

/// The saved state; null before the first `start` and after `stop`.
DriveState? loadState(PythonPath root, String app) {
  final file = _file(root, app);
  if (!file.existsSync()) return null;
  try {
    if (jsonDecode(file.readAsStringSync()) case {
      'unit': final String unit,
      'cdp_port': final int cdpPort,
      'url': final String url,
      'profile': final String profile,
    }) {
      return (unit: unit, cdpPort: cdpPort, url: url, profile: profile);
    }
  } on FormatException {
    // Said below.
  }
  throw DriveError(
    'state',
    '${file.path} is not a state file; delete it and run start',
    exitBrowser,
  );
}

/// Writes [state] of [app], and the folder for it.
void saveState(PythonPath root, String app, DriveState state) {
  final text = pythonJsonEncode({
    'unit': state.unit,
    'cdp_port': state.cdpPort,
    'url': state.url,
    'profile': state.profile,
  }, indent: 2);
  _file(root, app)
    ..parent.createSync(recursive: true)
    ..writeAsStringSync('$text\n');
}

/// Forgets the state of [app].
void clearState(PythonPath root, String app) {
  final file = _file(root, app);
  if (file.existsSync()) file.deleteSync();
}

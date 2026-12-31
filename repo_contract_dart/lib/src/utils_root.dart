import 'dart:io';

import 'package:python_compat/python_compat.dart';

/// The checkout of utils: its templates, its shared CSS and its other gates.
///
/// The compiled gate lives in a cache, so the launchers say where utils is.
PythonPath utilsRoot = PythonPath(
  Platform.environment['REPO_CONTRACT_UTILS'] ??
      '${Platform.environment['HOME']}/src/utils',
);

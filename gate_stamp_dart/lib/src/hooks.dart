import 'dart:io';

import 'package:gate_stamp/src/shell.dart';
import 'package:python_compat/python_compat.dart';
import 'package:python_config/python_config.dart';

const String _config = '.pre-commit-config.yaml';
const String _manual = 'manual';

/// The ids that `pre-commit run --hook-stage manual` would run, each once.
///
/// A hook without `stages` has those of `default_stages`, and without that key
/// all stages. Stages that only the manifest of another repo names are not
/// seen. Throws a [FormatException] for a config of another shape.
List<String> manualHookIds(Object? config) {
  if (!pythonTruthOf(config)) return [];
  if (config is! Map) throw const FormatException('is not a mapping');
  final byDefault =
      !config.containsKey('default_stages') ||
      _hasManual(config['default_stages']);
  final ids = <String>{};
  for (final repo in _listOf(config['repos'])) {
    if (repo is! Map) throw const FormatException('has a repo of no keys');
    for (final hook in _listOf(repo['hooks'])) {
      if (hook is! Map) throw const FormatException('has a hook of no keys');
      final manual = hook.containsKey('stages')
          ? _hasManual(hook['stages'])
          : byDefault;
      final id = hook.containsKey('id') ? pythonTextOf(hook['id']) : '';
      if (manual && id.isNotEmpty) ids.add(id);
    }
  }
  return ids.toList();
}

bool _hasManual(Object? stages) =>
    stages == _manual ||
    stages is! String &&
        stages != null &&
        _itemsOf(stages).any((stage) => pythonTextOf(stage) == _manual);

/// `value or []` of Python: an empty value of any kind is no list.
List<Object?> _listOf(Object? value) =>
    pythonTruthOf(value) ? _itemsOf(value) : const [];

List<Object?> _itemsOf(Object? value) => switch (value) {
  final List<Object?> list => list,
  final Map<Object?, Object?> map => map.keys.toList(),
  _ => throw const FormatException('has one value where a list belongs'),
};

/// The ids of this repo; a config that cannot be read ends the run.
List<String> manualIds() {
  try {
    return manualHookIds(pythonYamlDecode(File(_config).readAsStringSync()));
  } on FileSystemException catch (error) {
    final why = error.osError?.message ?? error.message;
    stderr.writeln('gate_stamp_hooks: cannot read $_config: $why');
  } on FormatException catch (error) {
    stderr.writeln('gate_stamp_hooks: $_config: ${error.message}');
  }
  throw const Stop(1);
}

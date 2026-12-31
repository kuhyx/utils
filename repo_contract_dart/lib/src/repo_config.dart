import 'package:python_compat/python_compat.dart';
import 'package:python_config/python_config.dart';
import 'package:repo_contract/src/files.dart';

/// The file of a repo (or an app in it) with its own settings.
const String configName = 'repo-contract.toml';

/// A table of [configName] is there but wrong.
class ConfigError extends FormatException {
  /// Creates the error.
  const ConfigError(super.message);
}

/// The tables of the settings of [folder]; null without the file.
Map<String, Object?>? readConfig(PythonPath folder) {
  final path = folder / configName;
  if (!isFile(path)) return null;
  final text = pythonReadText(path.text);
  if (text == null) throw const ConfigError('not valid TOML: not UTF-8');
  try {
    return pythonTomlDecode(text);
  } on FormatException catch (error) {
    throw ConfigError('not valid TOML: ${error.message}');
  }
}

/// The reason of `[name] skip` in the settings of [folder]; null without the
/// table.
String? tableSkip(PythonPath folder, String name) {
  final data = readConfig(folder);
  if (data == null || !data.containsKey(name)) return null;
  final table = data[name];
  if (table is! Map<String, Object?>) {
    throw ConfigError("'$name' must be a table: [$name]");
  }
  final unknown = table.keys.where((key) => key != 'skip').toList()
    ..sort(compareByCodePoint);
  if (unknown.isNotEmpty) {
    throw ConfigError('unknown key(s) in [$name]: ${unknown.join(', ')}');
  }
  final reason = table['skip'];
  if (reason is! String || pythonStrip(reason).isEmpty) {
    throw ConfigError('[$name] skip = "<reason>" needs a non-empty reason');
  }
  return reason;
}

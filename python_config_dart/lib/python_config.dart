/// Config files as the Python gates read them.
///
/// TOML as `tomllib`, YAML as `yaml.safe_load`, and `str()` of what they hold.
library;

export 'src/moment.dart' show PythonMoment;
export 'src/text.dart' show pythonTextOf, pythonTruthOf;
export 'src/toml.dart' show pythonTomlDecode;
export 'src/yaml.dart' show pythonYamlDecode;

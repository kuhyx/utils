# python_config (Dart)

Config files as the Python gates read them: `pythonTomlDecode` is `tomllib.loads` (Python 3.15, TOML 1.1), `pythonYamlDecode` is `yaml.safe_load`, `pythonTextOf` is `str()` of what they hold. Used by the Dart gates. Not part of `python_compat`, as the lock apps pin that and need no `yaml`.

- YAML is parsed by `package:yaml` (YAML 1.2). `yaml.dart` reads the plain scalars again by the YAML 1.1 rules of PyYAML: `on` is true, `1.10` is a float, `010` is eight.
- Both throw a `FormatException` for a broken file. Its words are not Python's.
- A key that is there twice: the last value wins, as in PyYAML. `package:yaml` refuses it, so `yaml.dart` gives the second one another name and parses again.
- Different from PyYAML: an anchor given twice is taken (the last one wins), and tags other than `!!str` are not the ones PyYAML has.
- A date or time is a `PythonMoment`: it holds the text that Python's `str` gives.

## Commands

- test: `dart test` (`test/python_twin_test.dart` reads 29000 random files with Python too; `SEED=n` gives other files)

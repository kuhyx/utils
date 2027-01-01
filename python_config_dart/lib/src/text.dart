import 'package:python_compat/python_compat.dart';
import 'package:python_config/src/moment.dart';

/// Python's `str(value)` of a value from a config file.
String pythonTextOf(Object? value) => switch (value) {
  final PythonMoment moment => moment.text,
  List() || Map() => _repr(value),
  _ => pythonStrOf(value),
};

String _repr(Object? value) => switch (value) {
  final String text => pythonReprOf(text),
  final List<Object?> list => '[${list.map(_repr).join(', ')}]',
  final Map<Object?, Object?> map =>
    '{${[for (final MapEntry(:key, :value) in map.entries) '${_repr(key)}: ${_repr(value)}'].join(', ')}}',
  // Python prints the call that makes it; no reader needs that text.
  _ => pythonTextOf(value),
};

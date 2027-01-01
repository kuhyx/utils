import 'package:python_compat/python_compat.dart';

/// [values] as Python prints a tuple.
String tupleOf(List<Object> values) {
  final inner = values
      .map((value) => value is String ? pythonReprOf(value) : '$value')
      .join(', ');
  return '($inner${values.length == 1 ? ',' : ''})';
}

/// The one of [values] that is called [name]; [trouble] starts the error.
T choiceNamed<T extends Enum>(List<T> values, String name, String trouble) =>
    values.asNameMap()[name] ??
    (throw FormatException(
      '$trouble ${pythonReprOf(name)}; '
      'choose one of ${tupleOf([for (final value in values) value.name])}',
    ));

/// Python's `repr` of a value from a JSON file.
String pythonWords(Object? value) =>
    value is String ? pythonReprOf(value) : pythonStrOf(value);

/// The text of a file, with the line ends of Python.
String textOf(PythonPath path) =>
    pythonReadText(path.text) ??
    (throw FormatException('cannot read $path as text'));

/// How Python's argparse reads a command line, for a port that must take the
/// same words as its twin.
library;

import 'package:python_compat/python_compat.dart';

/// What a command line got wrong.
class UsageError implements Exception {
  /// Creates the error.
  const UsageError(this.message);

  /// Which argument, and why.
  final String message;
}

/// Somebody asked for the help.
class HelpAsked implements Exception {
  /// Creates it.
  const HelpAsked();
}

/// How the text of an argument becomes its value.
enum Kind {
  /// Any text.
  text,

  /// A whole number.
  integer,

  /// A number.
  number;

  Object _read(String name, String text) {
    final trimmed = pythonStrip(
      text,
    ).replaceAll(RegExp('(?<=[0-9])_(?=[0-9])'), '');
    final value = switch (this) {
      Kind.text => text,
      Kind.integer =>
        RegExp(r'^[+-]?[0-9]+$').hasMatch(trimmed)
            ? int.tryParse(trimmed)
            : null,
      Kind.number => pythonFloatOf(text),
    };
    // No verb can do anything with an endless number or with none.
    if (value == null || (value is double && !value.isFinite)) {
      final type = this == Kind.integer ? 'int' : 'float';
      throw UsageError(
        'argument $name: invalid $type value: ${pythonReprOf(text)}',
      );
    }
    return value;
  }
}

/// An option `--name`; it takes [values] values, and none makes it a switch.
class Option {
  /// Creates the option.
  const Option({
    this.kind = Kind.text,
    this.values = 1,
    this.required = false,
    this.again = false,
    this.alone,
  });

  /// A switch.
  const Option.flag() : this(values: 0);

  /// What its values are.
  final Kind kind;

  /// How many values it takes.
  final int values;

  /// Whether it must be there.
  final bool required;

  /// Whether each use adds to a list; without it the last one counts.
  final bool again;

  /// Its value when none comes after it; null if one must.
  final Object? alone;
}

/// An argument with a place in place of a name.
typedef Place = ({String name, Kind kind, bool optional});

/// The arguments of one verb, read as Python's argparse does: options and
/// places in any order, `--name=value`, a clear start of a name, `--`, and
/// `-5` is a number. `package:args` takes the last for an option.
class Arguments {
  /// Creates the reader.
  const Arguments({this.options = const {}, this.places = const []});

  /// By name, with the two dashes.
  final Map<String, Option> options;

  /// In their order.
  final List<Place> places;

  /// The values by name: a text, a number, a list for more than one value or
  /// use, and true for a switch. What is not there has no entry. With [stopAtPlace] the
  /// first place ends the reading.
  ({Map<String, Object> values, List<String> rest, List<String> unknown}) read(
    List<String> arguments, {
    bool stopAtPlace = false,
  }) {
    final values = <String, Object>{};
    final unknown = <String>[];
    var place = 0;
    var i = 0;
    var onlyPlaces = false;
    while (i < arguments.length) {
      final argument = arguments[i];
      if (argument == '--' && !onlyPlaces) {
        onlyPlaces = true;
        i++;
        continue;
      }
      if (onlyPlaces || !_looksLikeOption(argument)) {
        if (stopAtPlace) {
          _require(values);
          return (values: values, rest: arguments.sublist(i), unknown: unknown);
        }
        if (place < places.length) {
          final (:name, :kind, optional: _) = places[place++];
          values[name] = kind._read(name, argument);
        } else {
          unknown.add(argument);
        }
        i++;
        continue;
      }
      i++;
      final cut = argument.indexOf('=');
      final typed = cut < 0 ? argument : argument.substring(0, cut);
      final inline = cut < 0 ? null : argument.substring(cut + 1);
      if (typed == '-h' || typed == '--help') throw const HelpAsked();
      final name = _full(typed);
      if (name == null) {
        unknown.add(argument);
        continue;
      }
      final option = options[name]!;
      final given = [?inline];
      if (option.values == 0) {
        if (inline != null) {
          throw UsageError(
            'argument $name: ignored explicit argument '
            '${pythonReprOf(inline)}',
          );
        }
        values[name] = true;
        continue;
      }
      while (inline == null &&
          given.length < option.values &&
          i < arguments.length &&
          !_looksLikeOption(arguments[i])) {
        given.add(arguments[i++]);
      }
      if (option.alone case final alone? when given.isEmpty) {
        values[name] = alone;
        continue;
      }
      if (given.length < option.values) {
        throw UsageError(
          'argument $name: expected '
          '${option.values == 1 ? 'one' : option.values} '
          '${option.values == 1 ? 'argument' : 'arguments'}',
        );
      }
      final read = [for (final text in given) option.kind._read(name, text)];
      if (option.again) {
        values[name] = [...?values[name] as List<Object>?, ...read];
      } else {
        values[name] = option.values == 1 ? read.single : read;
      }
    }
    _require(values);
    return (values: values, rest: const [], unknown: unknown);
  }

  void _require(Map<String, Object> values) {
    final missing = [
      for (final MapEntry(:key, :value) in options.entries)
        if (value.required && !values.containsKey(key)) key,
      for (final place in places)
        if (!place.optional && !values.containsKey(place.name)) place.name,
    ];
    if (missing.isEmpty) return;
    throw UsageError(
      'the following arguments are required: ${missing.join(', ')}',
    );
  }

  bool _looksLikeOption(String argument) {
    if (argument.length < 2 || !argument.startsWith('-')) return false;
    final name = argument.split('=').first;
    if (argument == '--' || name == '-h' || name == '--help') return true;
    if (options.keys.any((option) => option.startsWith(name))) return true;
    return !RegExp(r'^-\.?[0-9]').hasMatch(argument) && !argument.contains(' ');
  }

  String? _full(String typed) {
    if (options.containsKey(typed)) return typed;
    if (!typed.startsWith('--')) return null;
    final near = [
      for (final option in options.keys)
        if (option.startsWith(typed)) option,
    ];
    if (near.length < 2) return near.firstOrNull;
    throw UsageError('ambiguous option: $typed could match ${near.join(', ')}');
  }
}

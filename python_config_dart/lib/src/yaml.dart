import 'package:python_compat/python_compat.dart';
import 'package:python_config/src/moment.dart';
import 'package:yaml/yaml.dart';

// PyYAML reads YAML 1.1: `on` is true, `1.10` is a float, `010` is eight.
final RegExp _true = RegExp(r'^(?:yes|Yes|YES|true|True|TRUE|on|On|ON)$');
final RegExp _false = RegExp(r'^(?:no|No|NO|false|False|FALSE|off|Off|OFF)$');
final RegExp _null = RegExp(r'^(?:~|null|Null|NULL|)$');
final RegExp _int = RegExp(
  '^(?:[-+]?0b[0-1_]+|[-+]?0[0-7_]+|[-+]?(?:0|[1-9][0-9_]*)'
  r'|[-+]?0x[0-9a-fA-F_]+|[-+]?[1-9][0-9_]*(?::[0-5]?[0-9])+)$',
);
final RegExp _float = RegExp(
  r'^(?:[-+]?[0-9][0-9_]*\.[0-9_]*(?:[eE][-+][0-9]+)?'
  r'|\.[0-9][0-9_]*(?:[eE][-+][0-9]+)?'
  r'|[-+]?[0-9][0-9_]*(?::[0-5]?[0-9])+\.[0-9_]*'
  r'|[-+]?\.(?:inf|Inf|INF)|\.(?:nan|NaN|NAN))$',
);
final RegExp _anchor = RegExp(r'^&\S+\s*');
final RegExp _date = RegExp(r'^(\d{4})-(\d\d)-(\d\d)$');
final RegExp _time = RegExp(
  r'^(\d{4})-(\d\d?)-(\d\d?)(?:[Tt]|[ \t]+)(\d\d?):(\d\d):(\d\d)(?:\.(\d*))?'
  r'(?:[ \t]*(?:(Z)|([-+])(\d\d?)(?::(\d\d))?))?$',
);

/// Python's `yaml.safe_load`: maps, lists, text, numbers and [PythonMoment]s.
///
/// Throws a [FormatException] for what is no YAML.
Object? pythonYamlDecode(String text) {
  // Python takes the last value of a key that is there twice; `package:yaml`
  // refuses it, and tells where. So that key gets a name of its own at first.
  final twice = <String, String>{};
  var unique = text;
  while (true) {
    try {
      return _Reader(twice)._value(loadYamlNode(unique));
    } on YamlException catch (e) {
      final span = e.span;
      if (span == null || !e.message.startsWith('Duplicate mapping key')) {
        rethrow;
      }
      final (start, end) = (span.start.offset, span.end.offset);
      final name = '\ue000${twice.length}';
      twice[name] = unique.substring(start, end);
      unique = unique.replaceRange(start, end, '"$name"');
    }
  }
}

class _Reader {
  _Reader(this._twice);

  /// The source of each key that has another name.
  final Map<String, String> _twice;

  Object? _value(YamlNode node) => switch (node) {
    YamlMap() => _map(node),
    YamlList() => [for (final item in node.nodes) _value(item)],
    YamlScalar(style: ScalarStyle.PLAIN) => _plain(node),
    _ => node.value,
  };

  Map<Object?, Object?> _map(YamlMap node) {
    final merged = <Object?, Object?>{};
    final own = <Object?, Object?>{};
    for (final MapEntry(key: raw, value: node) in node.nodes.entries) {
      final source = _twice[(raw as YamlNode).value];
      final key = source == null ? raw : loadYamlNode(source);
      if (key is! YamlScalar) throw const FormatException('unhashable key');
      if (key.value == '<<' && key.style == ScalarStyle.PLAIN) {
        final parts = node is YamlList ? node.nodes.reversed : [node];
        for (final part in parts) {
          if (part is! YamlMap) throw const FormatException('nothing to merge');
          merged.addAll(_map(part));
        }
      } else {
        own[_value(key)] = _value(node);
      }
    }
    return merged..addAll(own);
  }
}

Object? _plain(YamlScalar node) {
  final source = node.span.text.replaceFirst(_anchor, '');
  // A tag decides the type, and folded lines are always text.
  if (source.startsWith('!') || source.contains('\n')) return node.value;
  final text = source.trimRight();
  if (_null.hasMatch(text)) return null;
  if (_true.hasMatch(text)) return true;
  if (_false.hasMatch(text)) return false;
  if (_int.hasMatch(text)) return _integer(text.replaceAll('_', ''));
  if (_float.hasMatch(text)) {
    return _real(text.replaceAll('_', '').toLowerCase());
  }
  return _moment(text) ?? text;
}

Object _integer(String text) {
  final negative = text.startsWith('-');
  final digits = text.replaceFirst(RegExp('^[-+]'), '');
  final BigInt size;
  if (digits.startsWith('0b')) {
    size = BigInt.parse(digits.substring(2), radix: 2);
  } else if (digits.startsWith('0x')) {
    size = BigInt.parse(digits.substring(2), radix: 16);
  } else if (digits.startsWith('0')) {
    size = BigInt.parse(digits, radix: 8);
  } else {
    size = digits
        .split(':')
        .fold(
          BigInt.zero,
          (sum, part) => sum * BigInt.from(60) + BigInt.parse(part),
        );
  }
  final number = negative ? -size : size;
  return number.isValidInt ? number.toInt() : number;
}

double _real(String text) {
  final digits = text.replaceFirst(RegExp('^[-+]'), '');
  final size = switch (digits) {
    '.inf' => double.infinity,
    '.nan' => double.nan,
    _ => digits.split(':').fold<double>(0, (sum, part) {
      return sum * 60 + pythonFloatOf(part)!;
    }),
  };
  return text.startsWith('-') ? -size : size;
}

PythonMoment? _moment(String text) {
  final match = _date.firstMatch(text) ?? _time.firstMatch(text);
  if (match == null) return null;
  int at(int group) => int.parse(match[group] ?? '0');
  final date = (at(1), at(2), at(3));
  if (match.groupCount == 3) return PythonMoment(date: date);
  final offset = match[9] == null ? null : at(10) * 60 + at(11);
  return PythonMoment(
    date: date,
    time: (at(4), at(5), at(6)),
    fraction: match[7] ?? '',
    offset: match[8] != null ? 0 : (match[9] == '-' ? -offset! : offset),
  );
}

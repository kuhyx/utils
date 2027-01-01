import 'dart:convert';
import 'dart:io';

import 'package:coverage_gaps/src/gap.dart';
import 'package:python_compat/python_compat.dart';
import 'package:python_compat/xml_strict.dart';
import 'package:xml/xml.dart';

/// How much of a report tells its format.
const int _headLength = 4000;

final RegExp _space = RegExp('^[$pythonSpaceClass]+');
final RegExp _lcovStart = RegExp(r'(?:^|\n)(?:TN|SF):');
final RegExp _underscore = RegExp('(?<=[0-9])_(?=[0-9])');
final RegExp _digits = RegExp(r'^[0-9]+$');
final RegExp _condition = RegExp(r'\(([0-9]+)/([0-9]+)\)');

/// Reads the report [path]; throws a [ReportError] if that fails.
({String format, List<FileGap> gaps}) loadReport(String path) {
  final shown = PythonPath(path);
  final text = _read(shown.text);
  final format = formatOf(text);
  try {
    return (format: format, gaps: gapsOf(format, text));
  } on FormatException catch (error) {
    throw ReportError('malformed $format report $shown: ${error.message}');
  } on XmlException catch (error) {
    throw ReportError('malformed $format report $shown: ${error.message}');
  }
}

String _read(String path) {
  final List<int> bytes;
  try {
    bytes = File(path).readAsBytesSync();
  } on FileSystemException catch (error) {
    final why = error.osError?.message ?? error.message;
    throw ReportError('cannot read $path: $why');
  }
  return utf8
      .decode(bytes, allowMalformed: true)
      .replaceAll(RegExp(r'\r\n?'), '\n');
}

/// `lcov`, `cobertura`, `jacoco` or `json`, from what [text] starts with.
String formatOf(String text) {
  final start = text.replaceFirst(_space, '');
  final head = String.fromCharCodes(start.runes.take(_headLength));
  if (head.startsWith('{')) return 'json';
  if (head.startsWith('<')) {
    if (head.contains('<report')) return 'jacoco';
    if (head.contains('<coverage')) return 'cobertura';
  } else if (_lcovStart.hasMatch(head)) {
    return 'lcov';
  }
  throw const ReportError('unrecognised coverage report format');
}

/// What [text], a report of [format], says of each file, in its order.
/// Throws a [FormatException] or an [XmlException] if it is broken.
List<FileGap> gapsOf(String format, String text) {
  final files = <String, FileRecord>{};
  FileRecord record(String path) => files.putIfAbsent(path, FileRecord.new);
  switch (format) {
    case 'lcov':
      _readLcov(text, record);
    case 'cobertura':
      _readCobertura(_rootOf(text), record);
    case 'jacoco':
      _readJacoco(_rootOf(text), record);
    default:
      _readJson(pythonJsonDecode(text), record);
  }
  return [for (final MapEntry(:key, :value) in files.entries) value.gapOf(key)];
}

typedef _Records = FileRecord Function(String path);

/// The records SF, DA and BRDA; `end_of_record` may be missing.
void _readLcov(String text, _Records record) {
  FileRecord? file;
  for (final raw in pythonSplitLines(text)) {
    final line = pythonStrip(raw);
    if (line.startsWith('SF:')) {
      file = record(line.substring(3));
    } else if (line == 'end_of_record') {
      file = null;
    } else if (file == null) {
      continue;
    } else if (line.startsWith('DA:')) {
      // A checksum may come third.
      final parts = line.substring(3).split(',');
      if (parts.length < 2) throw FormatException('no hit count in $line');
      file.addLine(_int(parts[0]), covered: _isSome(parts[1]));
    } else if (line.startsWith('BRDA:')) {
      final parts = line.substring(5).split(',');
      if (parts.length != 4) throw FormatException('not four parts in $line');
      final [at, block, branch, taken] = parts;
      file.addBranch(
        _int(at),
        _int(block),
        _digits.hasMatch(branch) ? _int(branch) : 0,
        covered: taken != '-' && taken != '0',
      );
    }
  }
}

XmlElement _rootOf(String text) {
  if (firstXmlError(text) case final at?) {
    final line = '\n'.allMatches(text.substring(0, at)).length + 1;
    throw FormatException('not well-formed, line $line');
  }
  return XmlDocument.parse(text).rootElement;
}

/// `coverage.xml` of coverage.py, gcovr and others.
void _readCobertura(XmlElement root, _Records record) {
  for (final type in root._all('class')) {
    final file = record(type.getAttribute('filename') ?? '');
    for (final node in type._all('line')) {
      final at = node._number('number');
      file.addLine(at, covered: _isSome(node.getAttribute('hits') ?? '0'));
      final match = _condition.firstMatch(
        node.getAttribute('condition-coverage') ?? '',
      );
      if (match == null) continue;
      final (hit, total) = (_int(match[1]!), _int(match[2]!));
      for (var i = 0; i < total; i++) {
        file.addBranch(at, 0, i, covered: i < hit);
      }
    }
  }
}

/// The lines of each `sourcefile`: `ci` instructions ran, `mb` branches were
/// missed and `cb` were taken.
void _readJacoco(XmlElement root, _Records record) {
  for (final package in root._all('package')) {
    final base = package.getAttribute('name') ?? '';
    for (final source in package._all('sourcefile')) {
      final name = source.getAttribute('name') ?? '';
      final file = record(base.isEmpty ? name : '$base/$name');
      for (final node in source._all('line')) {
        final at = node._number('nr');
        file.addLine(at, covered: _isSome(node.getAttribute('ci') ?? '0'));
        final (missed, taken) = (node._number('mb'), node._number('cb'));
        for (var i = 0; i < missed + taken; i++) {
          file.addBranch(at, 0, i, covered: i >= missed);
        }
      }
    }
  }
}

/// The output of `coverage json`, with or without branches.
void _readJson(Object? report, _Records record) {
  final whole = _as<Map<String, Object?>>(report, 'the report');
  final files = whole.containsKey('files')
      ? _as<Map<String, Object?>>(whole['files'], 'files')
      : const <String, Object?>{};
  for (final MapEntry(key: path, :value) in files.entries) {
    final data = _as<Map<String, Object?>>(value, path);
    List<Object?> list(String key) =>
        data.containsKey(key) ? _as(data[key], '$key of $path') : const [];
    final file = record(path);
    for (final line in list('executed_lines')) {
      file.addLine(_as(line, 'a line of $path'), covered: true);
    }
    for (final line in list('missing_lines')) {
      file.addLine(_as(line, 'a line of $path'), covered: false);
    }
    for (final (i, jump) in list('missing_branches').indexed) {
      final ends = _as<List<Object?>>(jump, 'a branch of $path');
      if (ends.length != 2) {
        throw FormatException('a branch of $path has not two ends');
      }
      // A jump from a negative line is the way into a function.
      final from = _as<int>(ends.first, 'a branch of $path');
      file.addBranch(from.abs(), 1, i, covered: false);
    }
    final totals = data.containsKey('summary')
        ? _as<Map<String, Object?>>(data['summary'], 'summary of $path')
        : const <String, Object?>{};
    final taken = totals.containsKey('covered_branches')
        ? _as<int>(totals['covered_branches'], 'covered_branches of $path')
        : 0;
    for (var i = 0; i < taken; i++) {
      file.addBranch(0, 2, i, covered: true);
    }
  }
}

T _as<T>(Object? value, String what) =>
    value is T ? value : throw FormatException('$what is of the wrong type');

/// Python's `int(text)`, as far as a count goes.
BigInt _count(String text) {
  final digits = pythonStrip(text).replaceAll(_underscore, '');
  final value = RegExp(r'^[+-]?[0-9]+$').hasMatch(digits)
      ? BigInt.tryParse(digits)
      : null;
  return value ??
      (throw FormatException('not a number: ${pythonReprOf(text)}'));
}

int _int(String text) {
  final value = _count(text);
  if (!value.isValidInt) throw FormatException('too big a number: $text');
  return value.toInt();
}

/// Whether a hit count is above zero; gcov writes some above 64 bits.
bool _isSome(String text) => _count(text) > BigInt.zero;

/// Reads elements as `xml.etree` does.
extension on XmlElement {
  /// Itself and what is under it, if it is a [tag] without a namespace.
  Iterable<XmlElement> _all(String tag) => [this, ...descendantElements].where(
    (element) =>
        element.name.qualified == tag && element.name.namespaceUri == null,
  );

  int _number(String attribute) => _int(getAttribute(attribute) ?? '0');
}

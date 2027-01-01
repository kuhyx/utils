import 'package:flutter_web_drive/src/errors.dart';
import 'package:python_compat/python_compat.dart';

/// How many labels a "not found" message lists.
const int hintLimit = 12;

/// One semantics node with its rectangle on the page, in CSS pixels.
class SemanticsNode {
  SemanticsNode._(Map<String, Object?> record)
    : id = (record['id']! as num).toInt(),
      tag = '${record['tag']}',
      role = '${record['role']}',
      label = '${record['label']}',
      value = pythonStrOf(record['value']),
      x = (record['x']! as num).toDouble(),
      y = (record['y']! as num).toDouble(),
      width = (record['w']! as num).toDouble(),
      height = (record['h']! as num).toDouble(),
      tappable = record['tappable'] == true,
      flags = [for (final flag in record['flags']! as List) '$flag'];

  /// The number in its id.
  final int id;

  /// The name of its element.
  final String tag;

  /// Its aria role, or empty.
  final String role;

  /// What a screen reader says.
  final String label;

  /// The value of a field or a slider, or empty.
  final String value;

  /// Its left edge.
  final double x;

  /// Its top edge.
  final double y;

  /// How wide it is.
  final double width;

  /// How high it is.
  final double height;

  /// Whether Flutter takes a tap on it.
  final bool tappable;

  /// `current`, `selected`, `checked`, `focused` and the like.
  final List<String> flags;

  /// The lines of its label: Flutter puts one between merged labels.
  late final List<String> lines = [
    for (final line in label.split('\n')) pythonStrip(line),
  ];

  /// Where a pointer lands to hit it.
  (double, double) get center => (x + width / 2, y + height / 2);

  /// Its label in one line.
  String get oneLine => lines.join(' | ');

  /// Whether a short list shows it: not a mere box around others.
  bool get interesting =>
      role.isNotEmpty || label.isNotEmpty || value.isNotEmpty || tappable;

  /// Whether [target] is the whole label, its [oneLine] or one line of it.
  /// With [contains] any part of the label, in any case.
  bool matches(String target, {bool contains = false}) => contains
      ? label.toLowerCase().contains(target.toLowerCase())
      : target == label || target == oneLine || lines.contains(target);

  /// `#id role "label" = "value" [tags] @x,y wxh`.
  @override
  String toString() {
    final tags = [if (tappable) 'tap', ...flags];
    return '#$id ${role.isEmpty ? tag : role} "$oneLine"'
        '${value.isEmpty ? '' : ' = "$value"'}'
        '${tags.isEmpty ? '' : ' [${tags.join(',')}]'}'
        ' @${pythonGeneral(x)},${pythonGeneral(y)}'
        ' ${pythonGeneral(width)}x${pythonGeneral(height)}';
  }
}

/// The nodes that the page gave.
List<SemanticsNode> parseNodes(Object? raw) {
  if (raw is! List) {
    final type = switch (raw) {
      null => 'NoneType',
      bool() => 'bool',
      int() => 'int',
      double() => 'float',
      String() => 'str',
      _ => 'dict',
    };
    throw DriveError('semantics', 'unexpected semantics payload: $type');
  }
  return [
    for (final record in raw)
      SemanticsNode._((record as Map).cast<String, Object?>()),
  ];
}

/// The nodes that match [target]: those that take a tap first, else in the
/// order of the page.
List<SemanticsNode> findNodes(
  List<SemanticsNode> nodes,
  String target, {
  bool contains = false,
}) {
  final hits = [
    for (final node in nodes)
      if (node.matches(target, contains: contains)) node,
  ];
  return [
    ...hits.where((node) => node.tappable),
    ...hits.where((node) => !node.tappable),
  ];
}

/// The nodes whose middle is as high as the node [anchor], without that one:
/// for "the button of Chapter 5". Empty when nobody is called [anchor].
List<SemanticsNode> nodesInRow(List<SemanticsNode> nodes, String anchor) {
  final row = findNodes(nodes, anchor).firstOrNull;
  if (row == null) return const [];
  return [
    for (final node in nodes)
      if (node.id != row.id &&
          row.y <= node.center.$2 &&
          node.center.$2 <= row.y + row.height)
        node,
  ];
}

/// One line per node. [filter] looks at label, role and value; [row] keeps
/// the row of one label; [all] shows the mere boxes too.
String formatTree(
  List<SemanticsNode> nodes, {
  String? filter,
  bool all = false,
  String? row,
}) {
  if (nodes.isEmpty) return '(no semantics nodes)';
  final needle = (filter ?? '').toLowerCase();
  final shown = [
    for (final node in (row ?? '').isEmpty ? nodes : nodesInRow(nodes, row!))
      if ((all || node.interesting) &&
          '${node.label}\n${node.role}\n${node.value}'.toLowerCase().contains(
            needle,
          ))
        node,
  ];
  return shown.isEmpty ? '(no matching semantics nodes)' : shown.join('\n');
}

/// What can be tapped, for a "not found" message that an agent can act on.
String tappableHint(List<SemanticsNode> nodes) {
  final labels = [
    for (final node in nodes)
      if (node.tappable && node.label.isNotEmpty) '"${node.oneLine}"',
  ];
  if (labels.isEmpty) return '(no tappable nodes)';
  final more = labels.length > hintLimit ? ', ...' : '';
  return '${labels.take(hintLimit).join(', ')}$more';
}

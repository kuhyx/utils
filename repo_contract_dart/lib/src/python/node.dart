/// A node of a Python syntax tree, named and ordered as in Python's `ast`.
class PyNode {
  /// A node with all it holds.
  PyNode(
    this.kind,
    this.line,
    this.children, {
    this.name = '',
    this.text,
    this.keys = const [],
  });

  /// The class in `ast`: `Call`, `keyword`, `Constant`.
  final String kind;

  /// The line of its first token.
  final int line;

  /// Every node in its fields, in the order of the fields.
  final List<PyNode> children;

  /// The name of a `Name`, `Attribute` or `keyword`, the operator of a
  /// `BinOp`, and the type of a `Constant`: str, bytes, int (also True and
  /// False) or other.
  final String name;

  /// What a string says.
  final String? text;

  /// The key of each value of a `Dict`; null for `**more`.
  final List<PyNode?> keys;

  /// The values of a `Dict`, which come after its keys.
  List<PyNode> get values => children.sublist(children.length - keys.length);

  /// This node and all under it.
  Iterable<PyNode> get all sync* {
    final left = [this];
    while (left.isNotEmpty) {
      final node = left.removeLast();
      yield node;
      left.addAll(node.children);
    }
  }
}

/// The source is no Python.
class PySyntaxError extends FormatException {
  /// Says why, and where.
  const PySyntaxError(super.message, this.line);

  /// Where reading stopped.
  final int line;

  @override
  String toString() => '$message (line $line)';
}

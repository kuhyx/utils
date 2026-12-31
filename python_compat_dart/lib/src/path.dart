import 'package:python_compat/src/text.dart';

/// A path as Python's `PurePosixPath` sees it.
extension type const PythonPath._(String text) {
  /// `Path(raw)`: without empty and `.` parts; two leading slashes stay two.
  factory PythonPath(String raw) {
    final root = raw.startsWith('//') && !raw.startsWith('///')
        ? '//'
        : (raw.startsWith('/') ? '/' : '');
    final rest = raw.split('/').where((p) => p.isNotEmpty && p != '.');
    final text = '$root${rest.join('/')}';
    return PythonPath._(text.isEmpty ? '.' : text);
  }

  String get _root =>
      text.startsWith('//') ? '//' : (text.startsWith('/') ? '/' : '');

  /// `path.parts`.
  List<String> get parts {
    if (text == '.') return const [];
    final rest = text.substring(_root.length);
    return [
      if (_root.isNotEmpty) _root,
      if (rest.isNotEmpty) ...rest.split('/'),
    ];
  }

  /// `path.name`.
  String get name {
    if (text == '.') return '';
    return text.substring(_root.length).split('/').last;
  }

  int get _dot {
    final body = name;
    var start = 0;
    while (start < body.length && body[start] == '.') {
      start++;
    }
    final at = body.lastIndexOf('.');
    return at > start ? at : -1;
  }

  /// `path.suffix`.
  String get suffix => _dot < 0 ? '' : name.substring(_dot);

  /// `path.stem`.
  String get stem => _dot < 0 ? name : name.substring(0, _dot);

  /// The folder it is in; the root and `.` are their own.
  PythonPath get parent {
    final own = name;
    if (own.isEmpty) return this;
    final cut = text.length - own.length;
    if (cut == 0) return PythonPath('.');
    return PythonPath(text.substring(0, cut == _root.length ? cut : cut - 1));
  }

  /// `path / other`.
  PythonPath operator /(String other) {
    if (other.startsWith('/')) return PythonPath(other);
    return PythonPath(text.endsWith('/') ? '$text$other' : '$text/$other');
  }

  /// `path.relative_to(root)`; null where Python raises ValueError.
  PythonPath? relativeTo(PythonPath root) {
    final (mine, theirs) = (parts, root.parts);
    if (root._root != _root || theirs.length > mine.length) return null;
    for (var i = 0; i < theirs.length; i++) {
      if (mine[i] != theirs[i]) return null;
    }
    return PythonPath(mine.sublist(theirs.length).join('/'));
  }

  /// The order of `sorted(paths)`.
  int compareTo(PythonPath other) {
    final (mine, theirs) = (text.split('/'), other.text.split('/'));
    for (var i = 0; i < mine.length && i < theirs.length; i++) {
      final order = compareByCodePoint(mine[i], theirs[i]);
      if (order != 0) return order;
    }
    return mine.length - theirs.length;
  }
}

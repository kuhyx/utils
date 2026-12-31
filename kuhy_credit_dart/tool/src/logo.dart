import 'package:xml/xml.dart';

/// One filled polygon: its colour and flat x, y, x, y, ... points.
typedef Shape = ({String fill, List<double> points});

/// The logo as a square size, a field colour and polygons on top.
typedef Logo = ({int size, String field, List<Shape> shapes});

const _svg = 'http://www.w3.org/2000/svg';
final _token = RegExp(r'[A-Za-z]|-?(?:\d+(?:\.\d*)?|\.\d+)');
final _letter = RegExp('[A-Za-z]');

/// Parses the M1 logo into flat polygons that every stack can draw.
///
/// The art is a square field rect plus filled paths of absolute M, L and Z
/// commands. Anything else is refused, and so are subpaths whose boxes
/// overlap: an overlap could be a hole, which a plain fill would paint over.
Logo parseLogo(String text) {
  final root = XmlDocument.parse(text).rootElement;
  final all = [root, ...root.descendantElements];
  if (all.any((e) => e.getAttribute('transform') != null)) {
    throw const FormatException(
      'transform attributes are unsupported: bake them into the path data',
    );
  }
  Iterable<XmlElement> named(String name, String? space) =>
      all.where((e) => e.name.local == name && e.name.namespaceUri == space);
  final field =
      named('rect', _svg).where(_isField).firstOrNull ??
      root.childElements
          .where((e) => e.name.local == 'rect' && e.name.namespaceUri == null)
          .where(_isField)
          .firstOrNull;
  final size = double.parse(
    _attribute(root, 'viewBox').trim().split(RegExp(r'\s+'))[2],
  ).toInt();
  if (field == null) throw const FormatException('logo has no rect id=field');
  final shapes = <Shape>[
    for (final path in [...named('path', _svg), ...named('path', null)])
      for (final points in _subpaths(_attribute(path, 'd')))
        (fill: _attribute(path, 'fill'), points: points),
  ];
  _checkDisjoint([for (final s in shapes) s.points]);
  return (size: size, field: _attribute(field, 'fill'), shapes: shapes);
}

bool _isField(XmlElement element) => element.getAttribute('id') == 'field';

String _attribute(XmlElement element, String name) =>
    element.getAttribute(name) ??
    (throw FormatException('<${element.name.local}> has no $name'));

/// Splits path data into point lists, one per M ... Z subpath.
List<List<double>> _subpaths(String d) {
  final rest = d.replaceAll(_token, ' ').replaceAll(RegExp(r'[\s,]'), '');
  if (rest.isNotEmpty) {
    throw FormatException('unparsed characters in path data: $rest');
  }
  final out = <List<double>>[];
  var current = <double>[];
  for (final match in _token.allMatches(d)) {
    final token = match[0]!;
    if (token == 'M' || token == 'L') continue;
    if (token == 'Z') {
      out.add(current);
      current = [];
    } else if (token.startsWith(_letter)) {
      throw FormatException('unsupported path command $token: only M, L and Z');
    } else {
      // Dart reads no "5.", Python does.
      current.add(double.parse(token.endsWith('.') ? '${token}0' : token));
    }
  }
  if (current.isNotEmpty) {
    throw const FormatException(
      'path data ends without Z: an open subpath would be dropped',
    );
  }
  return out;
}

void _checkDisjoint(List<List<double>> polygons) {
  final boxes = [for (final p in polygons) _box(p)];
  for (final (i, a) in boxes.indexed) {
    for (final b in boxes.skip(i + 1)) {
      if (a.left < b.right &&
          b.left < a.right &&
          a.top < b.bottom &&
          b.top < a.bottom) {
        throw const FormatException(
          'logo subpaths overlap: a hole needs a real path renderer',
        );
      }
    }
  }
}

({double left, double top, double right, double bottom}) _box(
  List<double> points,
) {
  if (points.isEmpty || points.length.isOdd) {
    throw const FormatException('a subpath needs pairs of numbers');
  }
  var (left, top, right, bottom) = (points[0], points[1], points[0], points[1]);
  for (var i = 2; i < points.length; i += 2) {
    final (x, y) = (points[i], points[i + 1]);
    if (x < left) left = x;
    if (x > right) right = x;
    if (y < top) top = y;
    if (y > bottom) bottom = y;
  }
  return (left: left, top: top, right: right, bottom: bottom);
}

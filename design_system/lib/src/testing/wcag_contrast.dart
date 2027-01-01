/// The contrast half of `expectWcagAaa`: each text and icon on the page against
/// the pixels around it.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 1.4.6 Contrast (Enhanced), and its figure for large text.
const double _text = 7;
const double _largeText = 4.5;

/// 1.4.11 Non-text Contrast.
const double _icon = 3;

/// A text or an icon and the colour it is meant to have.
typedef _Ink = ({String name, Color color, double need});

/// The texts and icons of the page that are too faint, less those in [skip].
Future<List<String>> contrastFaults(
  WidgetTester tester, {
  Iterable<Finder> skip = const [],
}) async {
  final view = tester.binding.renderViews.first;
  final shot = await _Shot.take(tester, view);
  final exempt = {for (final finder in skip) ...finder.evaluate()};
  final faults = <String>[];
  final places = <Element, Rect>{
    for (final element in [
      ...find.byType(RichText).evaluate(),
      ...find.byType(EditableText).evaluate(),
    ])
      if (_boxOf(element) case final box?)
        if (_visible(box, view) case final place?) element: place,
  };
  for (final MapEntry(key: element, value: place) in places.entries) {
    final box = _boxOf(element)!;
    if (_isExempt(element, exempt)) {
      continue;
    }
    final opacity = _opacity(box);
    // Not painted at all, as the hint under a resting label is not.
    if (opacity == 0) {
      continue;
    }
    // A line of text right above or below is no background.
    final others = [
      for (final other in places.entries)
        if (other.key != element &&
            !other.value.contains(place.center) &&
            other.value.overlaps(place.inflate(1)))
          other.value,
    ];
    final ground = shot.around(place, others);
    if (ground == null) {
      continue;
    }
    var found = _faint(element, opacity, ground);
    // The line around the text can hold the edge of a glyph, as that of a bold
    // one in a badge, or the border of a pill. What is behind a text shows when
    // the text is not painted.
    if (found.isNotEmpty && box is RenderParagraph) {
      final bare = await _Shot.inked(tester, view, box, _clear);
      found = _faint(element, opacity, bare.behind(place, others) ?? ground);
      // A text that no colour can show lies under something, as an open menu.
      if (found.isNotEmpty) {
        final loud = await _Shot.inked(tester, view, box, _loud);
        if (!loud.differs(bare, place)) {
          continue;
        }
      }
    }
    faults.addAll(found);
  }
  return faults;
}

/// The inks of [element] that are too faint on [ground].
List<String> _faint(Element element, double opacity, Color ground) {
  final faults = <String>[];
  for (final ink in _inks(element)) {
    final seen = Color.alphaBlend(
      ink.color.withValues(alpha: ink.color.a * opacity),
      ground,
    );
    final ratio = _ratio(seen, ground);
    if (ratio < ink.need - 0.01) {
      faults.add(
        '${ink.name} is ${ratio.toStringAsFixed(2)}:1, needs ${ink.need}:1 '
        '(${_hex(seen)} on ${_hex(ground)})',
      );
    }
  }
  return faults;
}

/// The inks of a text that is left out, and of one that stands out.
const Color _clear = Color(0x00000000);
const Color _loud = Color(0xFFFF00FF);

/// [span] with its glyphs in [ink]; a background of its own stays.
InlineSpan _inked(InlineSpan span, Color ink) {
  if (span is! TextSpan) {
    return span;
  }
  final style = span.style ?? const TextStyle();
  return TextSpan(
    text: span.text,
    style: style.foreground == null
        ? style.copyWith(color: ink)
        : style.copyWith(foreground: Paint()..color = ink),
    children: [
      for (final child in span.children ?? const <InlineSpan>[])
        _inked(child, ink),
    ],
  );
}

String _hex(Color color) =>
    '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

double _ratio(Color a, Color b) {
  final one = a.computeLuminance();
  final two = b.computeLuminance();
  return (math.max(one, two) + 0.05) / (math.min(one, two) + 0.05);
}

RenderBox? _boxOf(Element element) {
  final widget = element.widget;
  if (widget is EditableText) {
    final state = (element as StatefulElement).state as EditableTextState;
    return widget.controller.text.isEmpty ? null : state.renderEditable;
  }
  final box = element.renderObject;
  return box is RenderBox && box.hasSize ? box : null;
}

/// Part of a page under a dialog, of something turned off, or of an exempt
/// part.
bool _isExempt(Element element, Set<Element> exempt) {
  if (ModalRoute.of(element)?.isCurrent == false) {
    return true;
  }
  var found = exempt.contains(element);
  element.visitAncestorElements((parent) {
    final widget = parent.widget;
    found =
        found ||
        exempt.contains(parent) ||
        (widget is Semantics && widget.properties.enabled == false) ||
        (widget is ExcludeSemantics && widget.excluding && _isArt(parent));
    return !found;
  });
  return found;
}

/// Whether the hidden part sits in an image that has its own spoken name.
bool _isArt(Element element) {
  var art = false;
  element.visitAncestorElements((parent) {
    final widget = parent.widget;
    if (widget is Semantics) {
      art = widget.properties.image ?? false;
      return false;
    }
    return true;
  });
  return art;
}

List<_Ink> _inks(Element element) {
  final widget = element.widget;
  if (widget is EditableText) {
    return [_inkOf(widget.controller.text, widget.style)];
  }
  final inks = <_Ink>[];
  void visit(InlineSpan span, TextStyle above) {
    if (span is! TextSpan) {
      return;
    }
    final style = above.merge(span.style);
    final text = span.text ?? '';
    if (text.trim().isNotEmpty) {
      inks.add(_inkOf(text, style));
    }
    for (final child in span.children ?? const <InlineSpan>[]) {
      visit(child, style);
    }
  }

  visit((widget as RichText).text, const TextStyle());
  return inks;
}

_Ink _inkOf(String text, TextStyle style) {
  final color = style.foreground?.color ?? style.color ?? Colors.white;
  final first = text.runes.first;
  // The private use area is where icon fonts keep their signs.
  if ((first >= 0xE000 && first <= 0xF8FF) || first >= 0xF0000) {
    return (
      name: 'icon U+${first.toRadixString(16)}',
      color: color,
      need: _icon,
    );
  }
  final size = style.fontSize ?? 14;
  final bold = (style.fontWeight ?? FontWeight.normal).value >= 700;
  return (
    name: '"${text.length > 40 ? '${text.substring(0, 40)}…' : text}"',
    color: color,
    need: size >= 24 || (bold && size >= 18.66) ? _largeText : _text,
  );
}

double _opacity(RenderObject box) {
  var opacity = 1.0;
  for (RenderObject? at = box; at != null; at = at.parent) {
    opacity *= switch (at) {
      RenderOpacity() => at.opacity,
      RenderAnimatedOpacity() => at.opacity.value,
      _ => 1,
    };
  }
  return opacity;
}

/// Where [box] is on the page, or null when most of it is scrolled away.
Rect? _visible(RenderBox box, RenderView view) {
  final whole = MatrixUtils.transformRect(
    box.getTransformTo(null),
    Offset.zero & box.size,
  );
  var seen = whole.intersect(Offset.zero & view.size);
  RenderObject child = box;
  for (var at = box.parent; at != null; at = at.parent) {
    final clip = at.describeApproximatePaintClip(child);
    if (clip != null) {
      seen = seen.intersect(
        MatrixUtils.transformRect(at.getTransformTo(null), clip),
      );
    }
    child = at;
  }
  final enough = seen.width > whole.width / 2 && seen.height > whole.height / 2;
  return whole.isEmpty || !enough ? null : seen;
}

/// A picture of the page, one pixel for each logical one.
class _Shot {
  _Shot(this._bytes, this._width, this._height);

  final ByteData _bytes;
  final int _width;
  final int _height;

  static Future<_Shot> take(WidgetTester tester, RenderView view) async {
    final layer = view.debugLayer! as OffsetLayer;
    final shot = await tester.binding.runAsync(() async {
      final image = await layer.toImage(
        view.paintBounds,
        pixelRatio: 1 / view.flutterView.devicePixelRatio,
      );
      final bytes = await image.toByteData();
      final shot = _Shot(bytes!, image.width, image.height);
      image.dispose();
      return shot;
    });
    return shot!;
  }

  /// The page with the text of [paragraph] in [ink].
  static Future<_Shot> inked(
    WidgetTester tester,
    RenderView view,
    RenderParagraph paragraph,
    Color ink,
  ) async {
    final text = paragraph.text;
    paragraph.text = _inked(text, ink);
    await tester.pump();
    final shot = await take(tester, view);
    paragraph.text = text;
    await tester.pump();
    return shot;
  }

  /// Whether a pixel in [place] is not the same in [other].
  bool differs(_Shot other, Rect place) {
    final right = math.min(place.right.ceil(), _width);
    final bottom = math.min(place.bottom.ceil(), _height);
    for (var y = math.max(place.top.floor(), 0); y < bottom; y++) {
      for (var x = math.max(place.left.floor(), 0); x < right; x++) {
        final at = (y * _width + x) * 4;
        if (_bytes.getUint32(at) != other._bytes.getUint32(at)) {
          return true;
        }
      }
    }
    return false;
  }

  /// The commonest colour in the line of pixels just outside [place], less
  /// those in [texts].
  Color? around(Rect place, List<Rect> texts) =>
      _commonest(place.inflate(1), texts, inside: false);

  /// The commonest colour in [place], less the pixels in [texts].
  Color? behind(Rect place, List<Rect> texts) =>
      _commonest(place, texts, inside: true);

  /// The commonest colour on the edge of [box], or with [inside] in all of it.
  Color? _commonest(Rect box, List<Rect> texts, {required bool inside}) {
    final left = box.left.floor();
    final right = box.right.ceil() - 1;
    final top = box.top.floor();
    final bottom = box.bottom.ceil() - 1;
    final count = <int, int>{};
    void look(int x, int y) {
      final spot = Offset(x + 0.5, y + 0.5);
      if (x >= 0 &&
          y >= 0 &&
          x < _width &&
          y < _height &&
          !texts.any((text) => text.contains(spot))) {
        final pixel = _bytes.getUint32((y * _width + x) * 4);
        count[pixel] = (count[pixel] ?? 0) + 1;
      }
    }

    for (var x = left; x <= right; x++) {
      look(x, top);
      look(x, bottom);
    }
    for (var y = top; y <= bottom; y++) {
      look(left, y);
      look(right, y);
      for (var x = left + 1; inside && x < right; x++) {
        look(x, y);
      }
    }
    if (count.isEmpty) {
      return null;
    }
    final rgba = count.entries.reduce((a, b) => b.value > a.value ? b : a).key;
    return Color(0xFF000000 | rgba >> 8);
  }
}

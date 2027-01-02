/// What the screen shows, and what a finger landed on, read from the widgets.
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// The screen at one moment.
typedef Scene = ({
  /// The name of the page or dialog on top, with the tab he is on.
  String name,

  /// A password has the focus, or a web page shows: nothing is recorded.
  bool secret,

  /// A camera or a video shows: no picture.
  bool film,
});

/// What a finger landed on.
typedef Hit = ({
  /// The button, or for a dead spot the words beside it.
  String label,

  /// Nothing there reacts to a tap.
  bool dead,
});

/// The name for a field that has no label.
const field = 'field';

const _longest = 80;
final _noise = RegExp(
  r'[\uE000-\uF8FF\uFFFC\s]+|[\u{F0000}-\u{10FFFF}]+',
  unicode: true,
);

/// On one line, without the letters that are icons, and not too long.
String tidy(String text) {
  final line = text.replaceAll(_noise, ' ').trim();
  return line.length <= _longest ? line : line.substring(0, _longest);
}

/// Whether this field holds a password or a code, shown or not.
bool hides(EditableText w) =>
    w.obscureText ||
    w.keyboardType == TextInputType.visiblePassword ||
    (w.autofillHints ?? const []).any(
      (h) =>
          h.toLowerCase().contains('password') ||
          h == AutofillHints.oneTimeCode,
    );

/// Reads the whole tree, without what other pages or tabs cover.
Scene look() {
  var name = '';
  var tab = '';
  var secret = false;
  var film = false;
  void visit(Element e) {
    final w = e.widget;
    if (w is Semantics) {
      final p = w.properties;
      if (p.namesRoute ?? false) {
        // A dialog is only called "Alert": what it asks tells them apart.
        final said = {_own(w), if (p.scopesRoute ?? false) _below(e)}
          ..remove('');
        final full = said.isEmpty ? _below(e) : said.join(': ');
        if (full.isNotEmpty) name = tidy(full);
      }
      if (p.role == SemanticsRole.tab && (p.selected ?? false)) tab = words(e);
    } else if (w is EditableText && w.focusNode.hasFocus && hides(w)) {
      secret = true;
    } else if (e is RenderObjectElement) {
      secret |= e.renderObject is PlatformViewRenderBox;
      film |= e.renderObject is TextureBox;
    }
    e.debugVisitOnstageChildren(visit);
  }

  WidgetsBinding.instance.rootElement?.debugVisitOnstageChildren(visit);
  return (
    name: [name, tab].where((s) => s.isNotEmpty).toSet().join(': '),
    secret: secret,
    film: film,
  );
}

String _own(Widget w) => switch (w) {
  Semantics(:final properties) => tidy(
    properties.label ??
        properties.attributedLabel?.string ??
        properties.tooltip ??
        '',
  ),
  RichText(:final text) => tidy(
    text.toPlainText(includeSemanticsLabels: false),
  ),
  _ => '',
};

String _below(Element e) {
  var found = '';
  // What he typed is in there.
  if (e.widget is EditableText) return found;
  e.debugVisitOnstageChildren((c) {
    if (found.isEmpty) found = words(c);
  });
  return found;
}

/// The first words in this part of the screen. Never what he typed.
String words(Element e) {
  final own = _own(e.widget);
  return own.isNotEmpty ? own : _below(e);
}

/// The words of this, or of what stands around it, at most [up] steps away.
String wordsNear(Element e, {required int up}) {
  var found = words(e);
  var left = up;
  if (found.isEmpty) {
    e.visitAncestorElements((a) {
      found = words(a);
      return found.isEmpty && --left > 0;
    });
  }
  return found;
}

/// The label or hint of the field [e]: the words in the frame around it.
String fieldName(Element e, {String or = field}) {
  final most = (e.size?.height ?? 0) + 96;
  var found = '';
  e.visitAncestorElements((a) {
    final box = a.renderObject;
    if (box is! RenderBox || box.size.height > most) return false;
    found = words(a);
    return found.isEmpty;
  });
  return found.isEmpty ? or : found;
}

Element? _fieldIn(Element e) {
  if (e.widget is EditableText) return e;
  Element? found;
  e.debugVisitOnstageChildren((c) => found ??= _fieldIn(c));
  return found;
}

bool _taps(RawGestureDetector w) => w.gestures.values.any(
  (f) =>
      f is GestureRecognizerFactory<PrimaryPointerGestureRecognizer> ||
      f is GestureRecognizerFactory<DoubleTapGestureRecognizer> ||
      f is GestureRecognizerFactory<BaseTapAndDragGestureRecognizer>,
);

/// What is under [at] in the view [view].
Hit hit(Offset at, int view) {
  final result = HitTestResult();
  WidgetsBinding.instance.hitTestInView(result, at, view);
  final targets = [for (final entry in result.path) entry.target];
  for (final span in targets.whereType<TextSpan>()) {
    if (span.recognizer != null) {
      return (label: tidy(span.toPlainText()), dead: false);
    }
  }
  final deepest = targets.whereType<RenderObject>().firstOrNull;
  final element = deepest == null ? null : _elementOf(deepest);
  if (element == null) return (label: '', dead: true);

  final screen = WidgetsBinding.instance.renderViews
      .firstWhere((v) => v.flutterView.viewId == view)
      .size;
  Hit? found;
  Element? button;
  var most = 0.0;
  bool check(Element e) {
    final w = e.widget;
    if (button != null) {
      // The tooltip of an icon button stands around what reacts to the tap.
      // What is much larger than the button names a whole group.
      final box = e.renderObject;
      if (box is! RenderBox || box.size.height > most) return false;
      final own = w is Semantics ? _own(w) : '';
      if (own.isNotEmpty) found = (label: own, dead: false);
      return own.isEmpty;
    }
    if (w is ModalBarrier && w.dismissible) {
      found = (label: 'outside', dead: false);
    } else if (w is EditableText) {
      found = (label: fieldName(e), dead: false);
    } else if ('${w.runtimeType}'.endsWith('Slider')) {
      // It hears the finger by itself, and two packages have one.
      found = (label: fieldName(e, or: 'slider'), dead: false);
    } else if (w is RawGestureDetector && _taps(w)) {
      final size = e.size ?? Size.zero;
      // A page that only takes the focus off a field is not a button.
      if (size.width * size.height > screen.width * screen.height / 2) {
        return true;
      }
      final inside = _fieldIn(e);
      final said = inside == null ? words(e) : fieldName(inside);
      if (said.isNotEmpty) {
        found = (label: said, dead: false);
      } else {
        button = e;
        most = size.height + 48;
      }
    }
    return found == null;
  }

  if (check(element)) element.visitAncestorElements(check);
  return found ??
      (button != null
          ? (label: 'unnamed', dead: false)
          : (label: wordsNear(element, up: 6), dead: true));
}

Element? _elementOf(RenderObject target) {
  Element? found;
  void visit(Element e) {
    if (found != null) return;
    if (e is RenderObjectElement && identical(e.renderObject, target)) {
      found = e;
    } else {
      e.debugVisitOnstageChildren(visit);
    }
  }

  WidgetsBinding.instance.rootElement?.debugVisitOnstageChildren(visit);
  return found;
}

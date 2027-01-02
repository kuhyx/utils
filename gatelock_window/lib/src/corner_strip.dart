/// The strip in the corner of the first monitor, for the time a gate is stood
/// down but not done: else the lock comes back out of nowhere.
library;

import 'package:design_system/design_system.dart';
import 'package:flutter/widgets.dart';
import 'package:gatelock/gatelock.dart';
import 'package:gatelock_window/src/gate_theme.dart';

/// How wide the strip is, before the zoom of its monitor.
const kStripWidth = 420;

/// The pause between two looks at what the strip says.
const Duration kStripPause = Duration(seconds: 1);

/// The most lines under the title.
const kStripLines = 3;

/// A strip that the app draws itself, such as one with buttons: its size before
/// the zoom of the monitor, and its widget.
typedef StripPanel = ({
  Size Function(GateTheme theme) size,
  Widget Function(BuildContext context, GateTheme theme) build,
});

/// What the strip says.
@immutable
class StripContent {
  /// A bold [title] and up to [kStripLines] plain [lines].
  const new(this.title, [this.lines = const []]) : panel = null;

  /// The app's own [panel] in the place of text.
  const new drawn(StripPanel this.panel) : title = '', lines = const [];

  /// The app's own widget; null for a strip of text.
  final StripPanel? panel;

  /// The first line.
  final String title;

  /// The rest: the first in the accent colour, the others small.
  final List<String> lines;

  /// The lines that are drawn.
  Iterable<String> get shown => lines.take(kStripLines);
}

/// The styles of a strip with [content], from the title down.
List<(String, TextStyle)> _rows(StripContent content, GateTheme theme) => [
  (content.title, theme.label(AppPalette.textOnDark, bold: true)),
  for (final (index, line) in content.shown.indexed)
    (
      line,
      index == 0
          // wcag-ok: a lock is dark in both themes, and this is its accent.
          ? theme.body(AppPalette.accent)
          : theme.caption(AppPalette.mutedOnDark),
    ),
];

/// The size of a strip with [content], before the zoom.
Size _sizeOf(StripContent content, GateTheme theme) {
  if (content.panel case final panel?) return panel.size(theme);
  var height = 2 * theme.sm;
  for (final (text, style) in _rows(content, theme)) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout(maxWidth: kStripWidth - 2 * theme.md);
    height += painter.height;
    painter.dispose();
  }
  return Size(kStripWidth.toDouble(), height);
}

/// Where the strip with [content] goes on [monitor]: top right, as the work is
/// in the middle and the notifications are at the bottom.
Area stripArea(Monitor monitor, StripContent content, GateTheme theme) {
  final size = _sizeOf(content, theme);
  final (:left, :top, :width, height: _) = monitor.area;
  final zoom = zoomOf(monitor.area);
  final wide = (size.width * zoom).ceil();
  final gap = (theme.md * zoom).toInt();
  return (
    left: left + width - wide - gap,
    top: top + gap,
    width: wide,
    height: (size.height * zoom).ceil(),
  );
}

/// Draws the strip over the whole window, which [stripArea] has made small.
class CornerStrip extends StatelessWidget {
  /// Shows [content].
  const new({required this.content, required this.theme, super.key});

  /// What it says.
  final StripContent content;

  /// The sizes.
  final GateTheme theme;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppPalette.inkRaised1,
    child: content.panel?.build(context, theme) ?? _text(),
  );

  Widget _text() => Padding(
    padding: EdgeInsets.symmetric(vertical: theme.sm, horizontal: theme.md),
    child: OverflowBox(
      alignment: Alignment.topCenter,
      maxHeight: double.infinity,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (text, style) in _rows(content, theme))
            Text(
              text,
              // Only this style, as [stripArea] has measured it.
              style: style.copyWith(inherit: false),
              textAlign: TextAlign.center,
            ),
        ],
      ),
    ),
  );
}

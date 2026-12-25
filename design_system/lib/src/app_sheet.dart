/// A sheet that stays on the page and is dragged between three heights.
library;

import 'package:design_system/src/buttons.dart';
import 'package:design_system/src/tokens.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// Results over a map: the sheet lies on the page, at the bottom of a `Stack`,
/// and never leaves it. A sheet that comes and goes is `showModalBottomSheet`.
///
/// It rests at [least], at [size] and at [most]. A drag moves it, and so does a
/// tap on its handle, for a hand or a screen reader that cannot drag.
class AppSheet extends StatefulWidget {
  /// Creates the sheet.
  const AppSheet({required this.builder, this.size = 0.5, super.key});

  /// Lowest height, as a share of the space around the sheet.
  static const least = 0.15;

  /// Greatest height: a strip of the page stays in sight above it.
  static const most = 0.92;

  /// Builds the content. Its list takes the controller, so that a drag on the
  /// list moves the sheet until it is fully open, and then scrolls.
  final ScrollableWidgetBuilder builder;

  /// The height it starts at, between [least] and [most].
  final double size;

  @override
  State<AppSheet> createState() => _AppSheetState();
}

class _AppSheetState extends State<AppSheet> {
  final _sheet = DraggableScrollableController();

  List<double> get _stops => [AppSheet.least, widget.size, AppSheet.most];

  void _go(double size) => _sheet
      .animateTo(size, duration: AppDuration.base, curve: Curves.easeOut)
      .ignore();

  void _drag(DragUpdateDetails drag) => _sheet.jumpTo(
    _sheet
        .pixelsToSize(_sheet.pixels - drag.delta.dy)
        .clamp(AppSheet.least, AppSheet.most),
  );

  /// A flick goes to the next stop that way, a slow drag to the nearest one.
  void _drop(DragEndDetails drag) {
    final size = _sheet.size;
    final speed = drag.primaryVelocity ?? 0;
    final ahead = speed.abs() < kMinFlingVelocity
        ? _stops
        : _stops.where((stop) => speed < 0 ? stop > size : stop < size);
    _go(
      (ahead.isEmpty ? _stops : ahead).reduce(
        (a, b) => (a - size).abs() <= (b - size).abs() ? a : b,
      ),
    );
  }

  bool get _isOpen => _sheet.isAttached && _sheet.size > widget.size + 0.01;

  void _tap() => _go(_isOpen ? widget.size : AppSheet.most);

  @override
  void dispose() {
    _sheet.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final look = Theme.of(context).bottomSheetTheme;
    final words = MaterialLocalizations.of(context);
    return DraggableScrollableSheet(
      controller: _sheet,
      initialChildSize: widget.size,
      minChildSize: AppSheet.least,
      maxChildSize: AppSheet.most,
      snap: true,
      snapSizes: [widget.size],
      builder: (context, list) => Material(
        color: look.backgroundColor,
        shape: look.shape,
        clipBehavior: Clip.antiAlias,
        // Not a column: on a very low screen the lowest sheet is less high than
        // the handle, and a column would overflow.
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.only(top: AppButtonSize.touch),
              child: widget.builder(context, list),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: AppButtonSize.touch,
              child: ListenableBuilder(
                listenable: _sheet,
                builder: (context, handle) => Semantics(
                  button: true,
                  label: _isOpen
                      ? words.expandedIconTapHint
                      : words.collapsedIconTapHint,
                  child: handle,
                ),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _tap,
                  onVerticalDragUpdate: _drag,
                  onVerticalDragEnd: _drop,
                  child: Center(
                    child: Container(
                      width: 32,
                      height: 4,
                      decoration: BoxDecoration(
                        color: look.dragHandleColor,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Keeps the control the keyboard is on in sight.
library;

import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Scrolls the control the keyboard is on into view, out from under the
/// buttons that float over a page and a header that floats over a list
/// (WCAG 2.4.7 and 2.4.12).
///
/// Flutter scrolls only in the direction the keyboard walks. So after the last
/// control the first one got the focus and stayed out of sight.
///
/// An `AppPage` has it. An app with other pages puts [builder] into
/// `MaterialApp.builder`.
class ClearFocus extends StatefulWidget {
  /// Watches the focus of everything in [child].
  const ClearFocus({required this.child, super.key});

  /// The page, or the whole app.
  final Widget child;

  /// For `MaterialApp.builder`.
  static Widget builder(BuildContext context, Widget? child) =>
      ClearFocus(child: child!);

  @override
  State<ClearFocus> createState() => _ClearFocusState();
}

class _ClearFocusState extends State<ClearFocus> {
  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_focused);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_focused);
    super.dispose();
  }

  void _focused() {
    // A finger can scroll for itself.
    if (FocusManager.instance.highlightMode == FocusHighlightMode.touch) return;
    final focus = FocusManager.instance.primaryFocus;
    // After a frame the list has scrolled for itself, as far as it does.
    _afterFrame(() {
      if (_isMine(focus) && _show(focus!)) {
        _afterFrame(() {
          if (_isMine(focus)) _clear(focus);
        });
      }
    });
  }

  void _afterFrame(VoidCallback then) => WidgetsBinding.instance
    ..addPostFrameCallback((_) => then())
    ..ensureVisualUpdate();

  /// Whether [focus] is still there, and this is the nearest one around it:
  /// two that scroll for the same control would scroll twice as far.
  bool _isMine(FocusNode? focus) {
    final context = focus?.context;
    return context != null &&
        context.mounted &&
        context.findAncestorStateOfType<_ClearFocusState>() == this;
  }

  /// Scrolls [focus] into view; false when it is in nothing that scrolls.
  bool _show(FocusNode focus) {
    final context = focus.context!;
    final list = Scrollable.maybeOf(context, axis: Axis.vertical);
    if (list == null) return false;
    final view = _rectOf(list.context.findRenderObject()! as RenderBox);
    // What is taller than the view can not be all in it.
    if (focus.rect.height > view.height && focus.rect.overlaps(view)) {
      return true;
    }
    for (final policy in [
      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    ]) {
      // No duration: it is there at once.
      Scrollable.ensureVisible(context, alignmentPolicy: policy).ignore();
    }
    return true;
  }

  void _clear(FocusNode focus) {
    final context = focus.context!;
    final list = Scrollable.of(context, axis: Axis.vertical);
    final row = focus.rect;
    final by = switch (_overButtons(context, row)) {
      0 => -_underHeader(context, list, row),
      final lift => lift,
    };
    if (by == 0) return;
    final position = list.position;
    final up = position.axisDirection == AxisDirection.up;
    position.jumpTo(
      (position.pixels + (up ? -by : by)).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      ),
    );
  }

  /// How far [row] must rise to be free of the floating buttons of its page.
  double _overButtons(BuildContext context, Rect row) {
    final page = Scaffold.maybeOf(context);
    if (page == null) return 0;
    var lift = 0.0;
    void visit(Element element) {
      final widget = element.widget;
      // What scrolls along does not float over the row.
      if (widget is Scrollable) return;
      if (widget is FloatingActionButton ||
          identical(widget, page.widget.floatingActionButton)) {
        final buttons = _rectOf(element.renderObject! as RenderBox);
        if (buttons.overlaps(row)) lift = max(lift, row.bottom - buttons.top);
      } else {
        element.visitChildren(visit);
      }
    }

    page.context.visitChildElements(visit);
    return lift;
  }

  /// How much of [row] lies under a floating header of the [list] it is in.
  double _underHeader(BuildContext context, ScrollableState list, Rect row) {
    // What is in the header is on top of it.
    if (context.findAncestorWidgetOfExactType<SliverFloatingHeader>() != null) {
      return 0;
    }
    var under = 0.0;
    void visit(Element element) {
      final widget = element.widget;
      if (widget is Scrollable) return;
      if (widget is! SliverFloatingHeader) {
        element.visitChildren(visit);
        return;
      }
      final sliver = element.renderObject! as RenderSliver;
      if (sliver.geometry!.paintExtent == 0) return;
      sliver.visitChildren((child) {
        final header = _rectOf(child as RenderBox);
        if (header.overlaps(row)) under = header.bottom - row.top;
      });
    }

    list.context.visitChildElements(visit);
    return under;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

Rect _rectOf(RenderBox box) => box.localToGlobal(Offset.zero) & box.size;

/// A view for the content of a surface that may be too tall for its monitor.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:gatelock/gatelock.dart';

/// Lets the keys and the wheel reach everything. What fits cannot be moved.
///
/// It is the fallback, not the design: a lock must fit its monitor, so an
/// overflow goes to the log.
class GateScroll extends StatefulWidget {
  /// Shows [child]; in the middle when it fits and [center] is set.
  const new({
    required this.child,
    this.name = '',
    this.center = false,
    this.warn = warnOnStderr,
    super.key,
  });

  /// The content.
  final Widget child;

  /// What the log calls it.
  final String name;

  /// Whether content that fits is in the middle, not at the top.
  final bool center;

  /// Gets one line per overflow.
  final GateLog warn;

  @override
  State<GateScroll> createState() => _GateScrollState();
}

class _GateScrollState extends State<GateScroll> {
  final _scroll = ScrollController();
  double _told = 0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _go(double Function(ScrollPosition at) wanted) {
    if (!_scroll.hasClients) return;
    final at = _scroll.position;
    unawaited(
      at.moveTo(wanted(at).clamp(at.minScrollExtent, at.maxScrollExtent)),
    );
  }

  bool _onMetrics(ScrollMetricsNotification seen) {
    // A long text field inside has its own scrolling.
    if (seen.depth != 0) return false;
    final over = seen.metrics.maxScrollExtent;
    if (over > 0 && over != _told) {
      widget.warn(
        'the lock ${widget.name} is ${over.ceil()} px too tall for its '
        'monitor; the rest is reached by scrolling',
      );
    }
    _told = over;
    return false;
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.pageUp): () =>
          _go((at) => at.pixels - at.viewportDimension),
      const SingleActivator(LogicalKeyboardKey.pageDown): () =>
          _go((at) => at.pixels + at.viewportDimension),
      const SingleActivator(LogicalKeyboardKey.home): () =>
          _go((at) => at.minScrollExtent),
      const SingleActivator(LogicalKeyboardKey.end): () =>
          _go((at) => at.maxScrollExtent),
    },
    child: NotificationListener<ScrollMetricsNotification>(
      onNotification: _onMetrics,
      child: LayoutBuilder(
        builder: (context, room) => SingleChildScrollView(
          controller: _scroll,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: room.maxHeight,
              minWidth: room.maxWidth,
            ),
            child: Align(
              alignment: widget.center ? Alignment.center : Alignment.topCenter,
              child: widget.child,
            ),
          ),
        ),
      ),
    ),
  );
}

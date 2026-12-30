/// How far a wait is: a bar, with its steps and times beneath.
library;

import 'dart:async';

import 'package:design_system/src/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// [time] as a person reads it: `7 s`, `2 min 5 s`.
String waitTime(Duration time) {
  final s = time.inSeconds < 0 ? 0 : time.inSeconds;
  return s < 60 ? '$s s' : '${s ~/ 60} min ${s % 60} s';
}

/// The one sign that something is under way. Use it instead of
/// `CircularProgressIndicator`, which says neither how far nor how long
/// (kuhy, 2026-12-30: "get rid of progress ring and always show progress bar
/// preferably with steps beneath it").
///
/// Beneath the bar: the step that runs and how many there are, then the time
/// of this step and of all. It counts the time itself from when it is first
/// shown.
class AppProgress extends StatefulWidget {
  /// Creates the bar. Without [steps] and [value] it moves without an end.
  const AppProgress({
    this.steps = const [],
    this.at = 0,
    this.value,
    this.semanticsLabel = 'Busy',
    super.key,
  }) : _isSmall = false;

  /// Only the bar, as wide as an icon: in a button or at the end of a row.
  const AppProgress.small({this.value, this.semanticsLabel = 'Busy', super.key})
    : _isSmall = true,
      steps = const [],
      at = 0;

  /// The names of the steps, one word each.
  final List<String> steps;

  /// The index in [steps] of the one that runs.
  final int at;

  /// How much is done, 0 to 1. Null: the steps done so far.
  final double? value;

  /// What a screen reader says the wait is.
  final String semanticsLabel;

  final bool _isSmall;

  /// The widest it gets: over a whole PC window a bar reads as a border.
  static const double maxWidth = 360;

  /// The width of [AppProgress.small].
  static const double smallWidth = 24;

  @override
  State<AppProgress> createState() => _AppProgressState();
}

class _AppProgressState extends State<AppProgress> {
  int _all = 0;
  int _step = 0;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    if (widget._isSmall) return;
    _tick = Timer.periodic(
      const Duration(seconds: 1),
      (_) => setState(() {
        _all++;
        _step++;
      }),
    );
  }

  @override
  void didUpdateWidget(AppProgress old) {
    super.didUpdateWidget(old);
    if (old.at != widget.at) _step = 0;
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppProgress(:steps, :at, :value, :semanticsLabel) = widget;
    if (widget._isSmall) {
      // A box of a fixed size around it does not make the bar thicker.
      return Center(
        widthFactor: 1,
        heightFactor: 1,
        child: SizedBox(
          width: AppProgress.smallWidth,
          // Its words without its role: a button around it would take over the
          // role, and then be no button for a screen reader any more. On the
          // web it would also be a new element, without its id.
          child: Semantics(
            label: semanticsLabel,
            value: value == null
                ? null
                : '${(value.clamp(0, 1) * 100).round()}%',
            child: ExcludeSemantics(
              child: LinearProgressIndicator(value: value),
            ),
          ),
        ),
      );
    }
    final small = Theme.of(context).textTheme.bodySmall;
    final all = waitTime(Duration(seconds: _all));
    final step = steps.isEmpty ? '' : '${at + 1}/${steps.length} ${steps[at]}';
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: AppProgress.maxWidth),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.xs,
        children: [
          LinearProgressIndicator(
            value: value ?? (steps.isEmpty ? null : at / steps.length),
            semanticsLabel: semanticsLabel,
          ),
          Row(
            spacing: AppSpacing.sm,
            children: [
              Expanded(
                child: Text(
                  step,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: small,
                ),
              ),
              // Only for the eye: a screen reader would say each second.
              ExcludeSemantics(
                child: Text(
                  steps.isEmpty
                      ? all
                      : '${waitTime(Duration(seconds: _step))} / $all',
                  maxLines: 1,
                  style: small,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

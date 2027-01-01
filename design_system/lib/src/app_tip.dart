/// The one bubble that names a control: one word, and a short looping drawing
/// of what a click does.
library;

import 'package:design_system/src/app_demo.dart';
import 'package:design_system/src/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Gives [child] its bubble: on hover, on keyboard focus, and while a finger
/// stays on it. Such a long press does not act.
///
/// Every thing on a screen explains itself in at most one word, so [word] is
/// one word. Where that is not enough, [demo] shows it instead of more words.
/// A screen reader says [word] too: give [child] no `tooltip` of its own.
class AppTip extends StatefulWidget {
  /// Names [child] with [word].
  const AppTip({
    required this.word,
    required this.child,
    this.demo,
    this.above = false,
    super.key,
  });

  /// One word, or a word with live data in it.
  final String word;

  /// What a click does.
  final AppDemo? demo;

  /// The bubble goes above, so what lies below stays in view.
  final bool above;

  /// The control.
  final Widget child;

  /// How long the pointer rests before the bubble opens.
  static const hoverAfter = Duration(milliseconds: 150);

  @override
  State<AppTip> createState() => _AppTipState();
}

class _AppTipState extends State<AppTip> {
  final GlobalKey<RawTooltipState> _tip = GlobalKey();
  bool _hovered = false;

  void _focus(bool focused) {
    if (!focused) {
      RawTooltip.dismissAllToolTips();
      return;
    }
    // A click also moves the focus; only the keyboard needs the name.
    if (_hovered ||
        FocusManager.instance.highlightMode != FocusHighlightMode.traditional) {
      return;
    }
    // The control that lost the focus closes all bubbles, maybe after this.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _tip.currentState?.ensureTooltipVisible(),
    );
  }

  Offset _place(TooltipPositionContext at) => positionDependentBox(
    size: at.overlaySize,
    childSize: at.tooltipSize,
    target: at.target,
    verticalOffset: at.targetSize.height / 2 + AppSpacing.xs,
    preferBelow: !widget.above,
    margin: AppSpacing.xs,
  );

  @override
  Widget build(BuildContext context) => MouseRegion(
    opaque: false,
    onEnter: (_) => _hovered = true,
    onExit: (_) => _hovered = false,
    child: Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: _focus,
      // Else the word names a part around the control, which stays nameless.
      child: MergeSemantics(
        child: RawTooltip(
          key: _tip,
          semanticsTooltip: widget.word,
          hoverDelay: AppTip.hoverAfter,
          ignorePointer: true,
          positionDelegate: _place,
          tooltipBuilder: (_, shown) => FadeTransition(
            opacity: shown,
            child: _Bubble(widget.word, widget.demo),
          ),
          child: widget.child,
        ),
      ),
    ),
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.word, this.demo);

  final String word;
  final AppDemo? demo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sample = demo;
    return DecoratedBox(
      decoration:
          theme.tooltipTheme.decoration ??
          BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: AppSpacing.xs,
          children: [
            if (sample != null) AppDemoView(sample),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: AppDemoView.width),
              child: Text(
                word,
                textAlign: TextAlign.center,
                style:
                    theme.tooltipTheme.textStyle ?? theme.textTheme.bodyMedium,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

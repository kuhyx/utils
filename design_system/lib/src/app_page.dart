/// A page with no top bar.
library;

import 'package:design_system/src/clear_focus.dart';
import 'package:design_system/src/tokens.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// A screen of an app. It draws no top bar: "it just wastes precious vertical
/// space" (kuhy, 2026-12-31). The content starts under the clock.
///
/// The [name] is only spoken. What a title used to tell (a score, "3 of 9",
/// the name of the thing on the page) is content and belongs in the [body].
/// The [actions] lie over the page, in its bottom corner, in reach of a thumb.
/// A list on a page with actions ends with [room], so its last row comes free.
/// A control the keyboard walks to is scrolled into sight ([ClearFocus]).
class AppPage extends StatelessWidget {
  /// Creates a page around [body].
  const AppPage({
    required this.body,
    this.name,
    this.actions = const [],
    this.tabs,
    this.floatingActionButton,
    this.bottomNavigationBar,
    this.resizeToAvoidBottomInset,
    super.key,
  });

  /// What a scroll view adds at its end on a page with [actions]: the group,
  /// the space around it, and the phone's own strip for its gestures.
  static const room = EdgeInsets.only(
    bottom: kMinInteractiveDimension + 3 * AppSpacing.md,
  );

  /// From this width on the actions stand beside the [tabs].
  static const double _wide = 600;

  /// The content.
  final Widget body;

  /// What a screen reader calls the page.
  final String? name;

  /// Icon buttons for the whole page: search, share, settings.
  final List<Widget> actions;

  /// A `TabBar` or the `AppPlaces` of a wide window, over the [body].
  final Widget? tabs;

  /// The one main action, over the [actions].
  final Widget? floatingActionButton;

  /// The `NavigationBar`, or the button that ends a form.
  final Widget? bottomNavigationBar;

  /// As for a [Scaffold].
  final bool? resizeToAvoidBottomInset;

  /// Android has its own way back. A window and a web page do not.
  bool _needsBack(BuildContext context) =>
      (kIsWeb || defaultTargetPlatform != TargetPlatform.android) &&
      (ModalRoute.of(context)?.impliesAppBarDismissal ?? false);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final buttons = [if (_needsBack(context)) const BackButton(), ...actions];
    final beside = tabs != null && MediaQuery.widthOf(context) >= _wide;
    final page = Scaffold(
      resizeToAvoidBottomInset: resizeToAvoidBottomInset,
      bottomNavigationBar: bottomNavigationBar,
      floatingActionButton: _corner(beside ? const [] : buttons),
      body: SafeArea(
        bottom: false,
        child: tabs == null
            ? body
            : Column(
                children: [
                  Row(
                    children: [
                      Expanded(child: tabs!),
                      if (beside) ...buttons,
                    ],
                  ),
                  Expanded(child: body),
                ],
              ),
      ),
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value:
          (theme.brightness == Brightness.dark
                  ? SystemUiOverlayStyle.light
                  : SystemUiOverlayStyle.dark)
              .copyWith(statusBarColor: Colors.transparent),
      child: ClearFocus(
        child: name == null
            ? page
            : Semantics(
                namesRoute: true,
                explicitChildNodes: true,
                label: name,
                child: page,
              ),
      ),
    );
  }

  Widget? _corner(List<Widget> buttons) {
    if (buttons.isEmpty) return floatingActionButton;
    final group = _Actions(buttons);
    if (floatingActionButton == null) return group;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      spacing: AppSpacing.sm,
      children: [floatingActionButton!, group],
    );
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties
      ..add(StringProperty('name', name))
      ..add(
        DiagnosticsProperty<bool>(
          'resizeToAvoidBottomInset',
          resizeToAvoidBottomInset,
        ),
      );
  }
}

/// The raised group in the corner. Where it is too wide it takes a second row.
class _Actions extends StatelessWidget {
  const _Actions(this.buttons);

  final List<Widget> buttons;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHighest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        side: BorderSide(color: scheme.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Wrap(
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: buttons,
      ),
    );
  }
}

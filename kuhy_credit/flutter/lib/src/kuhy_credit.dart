import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:kuhy_credit/src/credit_data.g.dart';
import 'package:url_launcher/url_launcher.dart';

part 'kuhy_credit_logo.dart';

/// Opens [uri] in the system browser: a new tab on web, the browser app on
/// Android.
Future<void> openInBrowser(Uri uri) async {
  await launchUrl(
    uri,
    mode: LaunchMode.externalApplication,
    webOnlyWindowName: '_blank',
  );
}

/// The shared kuhy credit.
///
/// Shows the M1 logo. A tap (or Enter/Space) opens a small panel with the
/// logo and the credit text; a tap on the panel opens the website through
/// [launcher] and closes it. Escape, Back, a tap outside and a second logo
/// tap close the panel. The panel is a card in the app's theme.
class KuhyCredit extends StatefulWidget {
  /// Creates the credit.
  const KuhyCredit({
    super.key,
    this.size = 48,
    this.below = false,
    this.alignStart = false,
    this.launcher = openInBrowser,
  });

  /// Finds the logo button in tests.
  static const ValueKey<String> logoKey = ValueKey('kuhy_credit.logo');

  /// Finds the open panel in tests.
  static const ValueKey<String> panelKey = ValueKey('kuhy_credit.panel');

  /// Logo edge length in logical pixels.
  final double size;

  /// Open the panel under the logo instead of above it.
  final bool below;

  /// Align the panel's start edge with the logo instead of its end edge.
  final bool alignStart;

  /// Opens the website; replace it to stub the browser in tests.
  final Future<void> Function(Uri uri) launcher;

  @override
  State<KuhyCredit> createState() => _KuhyCreditState();
}

class _KuhyCreditState extends State<KuhyCredit> {
  final _portal = OverlayPortalController();
  final _link = LayerLink();
  // Only holds the logo's own focus node, so Escape can go back to it.
  final _logoFocus = FocusNode(canRequestFocus: false, skipTraversal: true);
  final _panelFocus = FocusNode();

  @override
  void dispose() {
    _logoFocus.dispose();
    _panelFocus.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_portal.isShowing) {
      _close();
      return;
    }
    setState(_portal.show);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _panelFocus.requestFocus(),
    );
  }

  void _close() {
    if (_portal.isShowing) setState(_portal.hide);
  }

  Future<void> _activate() async {
    _close();
    await widget.launcher(Uri.parse(kCreditUrl));
  }

  KeyEventResult _onPanelKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      _close();
      _logoFocus.traversalDescendants.first.requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.space) {
      unawaited(_activate());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final above = !widget.below;
    final end = !widget.alignStart;
    // Merged, not excluded: a screen reader must see that a key reaches it.
    final logo = MergeSemantics(
      child: Semantics(
        button: true,
        expanded: _portal.isShowing,
        label: kCreditText,
        child: Focus(
          focusNode: _logoFocus,
          includeSemantics: false,
          child: AppTap(
            key: KuhyCredit.logoKey,
            onTap: _toggle,
            child: ExcludeSemantics(child: _Logo(size: widget.size)),
          ),
        ),
      ),
    );
    // A stretching parent (ListView, Column.stretch) would force the logo
    // to the full row width: the painter then scaled the dark field across
    // the screen and the glyph fell outside the clip, an invisible logo.
    // Loosen the constraints here so the logo, the tap target and the panel
    // anchor all keep [KuhyCredit.size].
    return Center(
      widthFactor: 1,
      heightFactor: 1,
      child: PopScope(
        canPop: !_portal.isShowing,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _close();
        },
        child: TapRegion(
          groupId: this,
          onTapOutside: (_) => _close(),
          child: CompositedTransformTarget(
            link: _link,
            child: OverlayPortal(
              controller: _portal,
              overlayChildBuilder: (context) => CompositedTransformFollower(
                link: _link,
                targetAnchor: Alignment(end ? 1 : -1, above ? -1 : 1),
                followerAnchor: Alignment(end ? 1 : -1, above ? 1 : -1),
                offset: Offset(0, above ? -kSpaceSm : kSpaceSm),
                child: Align(
                  alignment: Alignment(end ? 1 : -1, above ? 1 : -1),
                  child: TapRegion(
                    groupId: this,
                    child: _Panel(
                      size: widget.size,
                      focusNode: _panelFocus,
                      onKey: _onPanelKey,
                      onTap: _activate,
                    ),
                  ),
                ),
              ),
              child: logo,
            ),
          ),
        ),
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({
    required this.size,
    required this.focusNode,
    required this.onKey,
    required this.onTap,
  });

  final double size;
  final FocusNode focusNode;
  final FocusOnKeyEventCallback onKey;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Semantics(
        link: true,
        child: Focus(
          focusNode: focusNode,
          onKeyEvent: onKey,
          child: AppCard(
            key: KuhyCredit.panelKey,
            onTap: onTap,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: kSpaceSm,
              children: [
                _Logo(size: size),
                const Text(kCreditText, textDirection: TextDirection.ltr),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

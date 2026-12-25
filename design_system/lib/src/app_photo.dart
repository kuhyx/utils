/// A picture in a page, and the same picture over the whole screen.
library;

import 'package:design_system/src/app_tap.dart';
import 'package:design_system/src/theme.dart';
import 'package:design_system/src/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// A photo, a cover or a thumbnail: [child] with the one picture corner.
class AppPhoto extends StatelessWidget {
  /// Creates a picture.
  const AppPhoto({
    required this.child,
    this.label,
    this.onTap,
    this.onLongPress,
    this.selected = false,
    super.key,
  });

  /// The picture itself.
  final Widget child;

  /// What a screen reader says for the tap.
  final String? label;

  /// Usually `showPhoto`.
  final VoidCallback? onTap;

  /// A second action, which must also be reachable without a long press.
  final VoidCallback? onLongPress;

  /// Draws the accent line that marks the picked picture of a group.
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final corners = BorderRadius.circular(AppRadius.sm);
    final picture = ClipRRect(borderRadius: corners, child: child);
    final marked = selected
        ? DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: corners,
              border: Border.all(
                color: Theme.of(context).colorScheme.primary,
                width: 2,
              ),
            ),
            child: picture,
          )
        : picture;
    return onTap == null && onLongPress == null
        ? marked
        : AppTap(
            label: label,
            onTap: onTap,
            onLongPress: onLongPress,
            child: marked,
          );
  }
}

/// Shows [child] over the whole screen until it is closed.
Future<void> showPhoto(
  BuildContext context, {
  required Widget child,
  String? title,
  List<Widget> actions = const [],
}) => Navigator.of(context, rootNavigator: true).push(
  MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) =>
        AppPhotoViewer(title: title, actions: actions, child: child),
  ),
);

/// The page of [showPhoto]: dark in both themes, so that nothing outshines the
/// picture. Two fingers or a double tap make it bigger.
class AppPhotoViewer extends StatefulWidget {
  /// Creates the page.
  const AppPhotoViewer({
    required this.child,
    this.title,
    this.actions = const [],
    super.key,
  });

  /// The picture, drawn as big as the screen allows.
  final Widget child;

  /// Its name.
  final String? title;

  /// Icon buttons: save, share.
  final List<Widget> actions;

  @override
  State<AppPhotoViewer> createState() => _AppPhotoViewerState();
}

class _AppPhotoViewerState extends State<AppPhotoViewer> {
  static const double _close = 3;
  final _zoom = TransformationController();
  Offset _tapped = Offset.zero;

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  void _toggle() {
    final whole = _zoom.value.getMaxScaleOnAxis() <= 1;
    final corner = _tapped * (1 - _close);
    _zoom.value = whole
        ? (Matrix4.translationValues(corner.dx, corner.dy, 0)
            ..scaleByDouble(_close, _close, 1, 1))
        : Matrix4.identity();
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: buildDarkTheme(),
    child: Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.close),
        ),
        title: widget.title == null ? null : Text(widget.title!),
        actions: widget.actions,
      ),
      body: SafeArea(
        child: GestureDetector(
          onDoubleTapDown: (tap) => _tapped = tap.localPosition,
          onDoubleTap: _toggle,
          child: InteractiveViewer(
            transformationController: _zoom,
            maxScale: 8,
            clipBehavior: Clip.none,
            child: SizedBox.expand(child: FittedBox(child: widget.child)),
          ),
        ),
      ),
    ),
  );
}

/// Draws the lock: one surface at the place of each monitor, or the strip.
library;

import 'package:design_system/design_system.dart';
import 'package:gatelock/gatelock.dart';
import 'package:gatelock_window/src/corner_strip.dart';
import 'package:gatelock_window/src/gate_theme.dart';
import 'package:gatelock_window/src/gate_window.dart';
import 'package:material_ui/material_ui.dart';

/// One monitor, for the app that draws on it.
typedef GateSurface = ({Monitor monitor, GateTheme theme, bool first});

/// The one window, which reaches over all monitors.
///
/// What is between the monitors is black, so nothing of the desktop shows.
class GateApp extends StatefulWidget {
  /// Shows [window]; [surface] draws the app on one monitor.
  const new({required this.window, required this.surface, super.key});

  /// What is on the screen.
  final GateWindow window;

  /// The app on one monitor. It keeps its state while the monitor is on, and
  /// all of them act on the same lock. Text that is typed needs one controller
  /// for all, so that every monitor shows it.
  final Widget Function(BuildContext context, GateSurface surface) surface;

  @override
  State<GateApp> createState() => _GateAppState();
}

class _GateAppState extends State<GateApp> {
  /// The keys stay inside one monitor: Tab goes round there.
  final Map<String, FocusScopeNode> _scopes = {};

  @override
  void initState() {
    super.initState();
    widget.window.addListener(_changed);
    _changed();
  }

  @override
  void dispose() {
    widget.window.removeListener(_changed);
    for (final scope in _scopes.values) {
      scope.dispose();
    }
    super.dispose();
  }

  void _changed() {
    final on = {for (final one in widget.window.monitors) one.name};
    final gone = [
      for (final name in _scopes.keys)
        if (!on.contains(name)) name,
    ];
    final old = [for (final name in gone) ?_scopes.remove(name)];
    var place = -1;
    for (final scope in old) {
      if (scope.hasFocus) place = _placeOf(scope);
    }
    for (final name in on) {
      _scopes[name] ??= FocusScopeNode(debugLabel: name);
    }
    setState(() {});
    // The keys may have been on a monitor that is gone, or nowhere yet.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final scope in old) {
        scope.dispose();
      }
      if (!mounted || _scopes.values.any((scope) => scope.hasFocus)) return;
      final scope = _scopes[widget.window.main?.name]?..requestFocus();
      // Every monitor shows the same, so the typing goes on at the same place.
      if (scope != null && place >= 0) {
        scope.traversalDescendants.elementAtOrNull(place)?.requestFocus();
      }
    });
  }

  static int _placeOf(FocusScopeNode scope) => scope.traversalDescendants
      .toList()
      .indexWhere((node) => node.hasPrimaryFocus);

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    color: Colors.black,
    theme: buildDarkTheme(),
    home: MediaQuery.withNoTextScaling(
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Builder(builder: _content),
      ),
    ),
  );

  Widget _content(BuildContext context) {
    final window = widget.window;
    final main = window.main;
    final strip = window.strip;
    final on = window.stripMonitor;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    if (strip != null && on != null) {
      return Zoomed(
        zoom: zoomOf(on.area) / ratio,
        child: CornerStrip(
          content: strip,
          theme: GateTheme(densityOf(on.area.height)),
        ),
      );
    }
    return Stack(
      children: [
        for (final monitor in window.monitors)
          Positioned.fromRect(
            key: ValueKey(monitor.name),
            rect: _logical(monitor.area, ratio),
            child: FocusScope(
              node: _scopes[monitor.name],
              child: Zoomed(
                zoom: zoomOf(monitor.area) / ratio,
                // Its own overlay: the tip of a button stays on its monitor.
                child: Overlay.wrap(
                  child: ColoredBox(
                    color: AppPalette.ink,
                    child: Builder(
                      builder: (context) => widget.surface(context, (
                        monitor: monitor,
                        theme: GateTheme(densityOf(monitor.area.height)),
                        first: monitor == main,
                      )),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// X counts in pixels, Flutter in its own unit.
  static Rect _logical(Area area, double ratio) => Rect.fromLTWH(
    area.left / ratio,
    area.top / ratio,
    area.width / ratio,
    area.height / ratio,
  );
}

/// Short looping drawings of what a click does, in place of words.
library;

import 'dart:async';
import 'dart:convert';

import 'package:design_system/src/app_demo_table.dart';
import 'package:design_system/src/smooth_web.dart';
import 'package:design_system/src/status_colors.dart';
import 'package:design_system/src/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// What a click does. The bars in a drawing stand for the things on the
/// screen, never for kuhy's own data.
enum AppDemo {
  /// One more.
  add,

  /// One less.
  remove,

  /// A part gets other words.
  edit,

  /// The same once more.
  copy,

  /// What was removed is back.
  undo,

  /// What was undone is done again.
  redo,

  /// Put in order.
  sort,

  /// Moved by hand.
  drag,

  /// Only the ones that fit stay.
  filter,

  /// Looks for one.
  search,

  /// Both sides get the same.
  sync,

  /// Goes to somebody.
  send,

  /// Comes in and is kept here.
  download,

  /// Goes out from here.
  upload,

  /// Ticked off.
  done,

  /// Runs.
  play,

  /// Not shown any more.
  hide,

  /// Shown again.
  show,

  /// Stays on top.
  pin,

  /// Becomes big, with all that is in it.
  open,

  /// Becomes small again.
  close,

  /// Several are picked.
  select,

  /// Cannot be changed.
  lock,

  /// Can be changed again.
  unlock,

  /// Moves to a later day.
  later,

  /// On and off.
  toggle,

  /// Two become one.
  merge,

  /// One becomes two.
  split,

  /// The same, only bigger.
  zoom,

  /// Time runs out.
  timer,
}

/// Plays [demo] in a loop. With reduced motion its last moment stands still:
/// that says enough. So it does after a few [rounds].
class AppDemoView extends StatefulWidget {
  /// Creates the drawing of [demo].
  const AppDemoView(this.demo, {super.key});

  /// What a click does.
  final AppDemo demo;

  /// How often it plays; null is without end. Without WebGL each moment of it
  /// draws the whole page again, so a page at rest never came to rest.
  @visibleForTesting
  static int? rounds = drawSmoothly() ? 3 : null;

  /// How wide a drawing is.
  static const double width = 144;

  /// How high a drawing is.
  static const double height = 52;

  @override
  State<AppDemoView> createState() => _AppDemoViewState();
}

class _AppDemoViewState extends State<AppDemoView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
    value: 1,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _loop.value = 1;
    } else {
      unawaited(
        _loop
            .repeat(count: AppDemoView.rounds)
            .whenComplete(() => _loop.value = 1),
      );
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final status = context.statusColors;
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          size: const Size(AppDemoView.width, AppDemoView.height),
          painter: AppDemoPainter(widget.demo, _loop, {
            'p': colors.onSurfaceVariant.withValues(alpha: 0.6),
            'a': colors.primary,
            'g': status.success,
            'b': status.danger,
            's': colors.surfaceContainer,
          }),
        ),
      ),
    );
  }
}

/// Draws one moment of a sample from the shared table.
class AppDemoPainter extends CustomPainter {
  /// Draws [demo] at [time] (0 to 1) in [colors], keyed as in the table.
  AppDemoPainter(this.demo, this.time, this.colors) : super(repaint: time);

  /// What a click does.
  final AppDemo demo;

  /// Where in the loop the drawing is.
  final Animation<double> time;

  /// p plain, a accent, g good, b bad, s surface.
  final Map<String, Color> colors;

  static final Map<String, dynamic> _table =
      jsonDecode(appDemoTable) as Map<String, dynamic>;

  /// Where a shape is at [t]: x, y, width, height, opacity, and its colour.
  (List<double>, Color) _at(List<dynamic> frames, double t) {
    List<double> numbers(List<dynamic> frame) => [
      for (final n in frame.sublist(1, 6)) (n as num).toDouble(),
    ];
    double when(int i) => ((frames[i] as List).first as num).toDouble();
    Color colour(int i) => colors[(frames[i] as List).last]!;
    final next = List.generate(
      frames.length,
      (i) => i,
    ).where((i) => when(i) > t).firstOrNull;
    if (next == null || next == 0) {
      final i = next ?? frames.length - 1;
      return (numbers(frames[i] as List), colour(i));
    }
    final part = (t - when(next - 1)) / (when(next) - when(next - 1));
    final eased = part * part * (3 - 2 * part);
    final from = numbers(frames[next - 1] as List);
    final to = numbers(frames[next] as List);
    return (
      [for (var i = 0; i < 5; i++) from[i] + (to[i] - from[i]) * eased],
      Color.lerp(colour(next - 1), colour(next), eased)!,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.width / AppDemoView.width, size.height / AppDemoView.height)
      ..drawRRect(
        RRect.fromRectAndRadius(
          Offset.zero & const Size(AppDemoView.width, AppDemoView.height),
          const Radius.circular(AppRadius.sm),
        ),
        Paint()..color = colors['s']!,
      );
    final samples = _table['samples'] as Map<String, dynamic>;
    for (final shape in samples[demo.name] as List) {
      final [kind, frames] = shape as List;
      final (place, colour) = _at(frames as List, time.value);
      _draw(canvas, kind as String, place, colour);
    }
    canvas.restore();
  }

  void _draw(Canvas canvas, String kind, List<double> place, Color colour) {
    final [x, y, w, h, opacity] = place;
    if (opacity <= 0 || w <= 0) return;
    final paint = Paint()..color = colour.withValues(alpha: colour.a * opacity);
    final rect = Rect.fromLTWH(x, y, w, h);
    final round = RRect.fromRectAndRadius(
      rect,
      Radius.circular(kind == 'bar' ? rect.shortestSide / 2 : 4),
    );
    if (kind == 'bar' || kind == 'block') {
      return canvas.drawRRect(round, paint);
    }
    paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = kind == 'box' ? 1.5 : 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (kind == 'box') return canvas.drawRRect(round, paint);
    final marks = _table['marks'] as Map<String, dynamic>;
    for (final line in marks[kind] as List) {
      final at = [for (final n in line as List) (n as num).toDouble()];
      final path = Path()..moveTo(x + at[0] * w, y + at[1] * h);
      for (var i = 2; i < at.length; i += 2) {
        path.lineTo(x + at[i] * w, y + at[i + 1] * h);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(AppDemoPainter oldDelegate) =>
      demo != oldDelegate.demo || colors['a'] != oldDelegate.colors['a'];
}

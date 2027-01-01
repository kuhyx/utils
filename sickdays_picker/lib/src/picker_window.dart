import 'dart:async';
import 'dart:ui';

import 'package:design_system/design_system.dart';
import 'package:kuhy_credit/kuhy_credit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sickdays/sickdays.dart';
import 'package:sickdays_picker/src/day_block.dart';
import 'package:sickdays_picker/src/keep_panel.dart';
import 'package:sickdays_picker/src/locker_icons.dart';
import 'package:sickdays_picker/src/month_calendar.dart';
import 'package:sickdays_picker/src/sick_day_writer.dart';

/// The month, the sick days ahead, and the panel of the day that was picked.
class PickerWindow extends StatefulWidget {
  /// A window on the pool of [writer].
  const PickerWindow({required this.writer, super.key});

  /// The pool, and the only way to write to it.
  final SickDayWriter writer;

  @override
  State<PickerWindow> createState() => _PickerWindowState();
}

class _PickerWindowState extends State<PickerWindow> {
  /// Wide enough for seven cells that a finger can hit.
  static const double _calendarWidth = 380;

  /// From here on the panel fits beside the calendar.
  static const double _wide = 640;

  late final AppLifecycleListener _lifecycle;
  late Day _month = Day(_today.year, _today.month, 1);
  Map<Day, Set<Locker>> _sick = const {};

  /// The open panel. Its key is new each time, so it reads the day afresh.
  ({Day day, Key key})? _panel;

  /// Why the picked day has no panel, or why the window still stays open.
  DayBlock? _block;
  bool _isSaved = false;

  /// Counts the picks, so that a slow check of an old one changes nothing.
  int _picks = 0;

  SickDays get _days => widget.writer.days;
  Day get _today => _days.pool.today;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onExitRequested: _leave);
    unawaited(_reload());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// Lets a running sync end first, else the phone would not hear of the day.
  Future<AppExitResponse> _leave() async {
    if (widget.writer.isBusy) {
      setState(() => _block = DayBlock.busy);
      await widget.writer.idle;
    }
    return AppExitResponse.exit;
  }

  Future<void> _reload() async {
    final entries = await _days.sickDays();
    if (!mounted) return;
    setState(() => _sick = {for (final day in entries) day.day: day.keep});
  }

  Future<void> _pick(Day day) async {
    final pick = ++_picks;
    setState(() {
      _panel = null;
      _block = null;
      _isSaved = false;
    });
    final block = await _days.isSickDay(day)
        ? null
        : await DayBlock.ofFreeDay(_days, day);
    if (!mounted || pick != _picks) return;
    setState(() {
      _block = block;
      if (block == null) _panel = (day: day, key: UniqueKey());
    });
  }

  void _saved(SickDay? entry, Key panel) {
    if (!mounted) return;
    unawaited(_reload());
    // Another day may be open by now; it stays.
    if (_panel?.key != panel) return;
    setState(() {
      _panel = null;
      _isSaved = entry != null;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  child: Flex(
                    direction:
                        box.maxWidth <
                            MediaQuery.textScalerOf(context).scale(_wide)
                        ? Axis.vertical
                        : Axis.horizontal,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: AppSpacing.lg,
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: _calendarWidth,
                        ),
                        child: _calendar(),
                      ),
                      if (_panel case (:final day, :final key))
                        KeepPanel(
                          key: key,
                          day: day,
                          writer: widget.writer,
                          onSaved: (entry) => _saved(entry, key),
                          onCancel: () => setState(() => _panel = null),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const Align(alignment: Alignment.centerRight, child: KuhyCredit()),
          ],
        ),
      ),
    ),
  );

  Widget _calendar() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: AppSpacing.sm,
    children: [
      // It keeps its room when empty, so that the month does not jump.
      SizedBox(
        height: AppSpacing.lg,
        child: switch (_block) {
          final block? => Icon(
            block.icon,
            color: block.colorIn(context),
            semanticLabel: block.name,
          ),
          null when _isSaved => Icon(
            Icons.check,
            color: context.statusColors.success,
            semanticLabel: 'Saved',
          ),
          null => null,
        },
      ),
      MonthCalendar(
        month: _month,
        today: _today,
        sick: _sick,
        onDay: _pick,
        onMonth: (month) {
          setState(() => _month = month);
          unawaited(_reload());
        },
      ),
      const SizedBox(height: AppSpacing.sm),
      const Icon(
        Icons.sick_outlined,
        color: sickColor,
        semanticLabel: 'Sick days ahead',
      ),
      for (final MapEntry(key: day, value: kept) in _sick.entries)
        if (!(day < _today))
          Wrap(
            key: ValueKey('ahead-$day'),
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.sm,
            children: [
              Text('$day'),
              for (final locker in Locker.values)
                if (kept.contains(locker))
                  Icon(
                    locker.icon,
                    size: AppTextSize.body,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    semanticLabel: locker.name,
                  ),
            ],
          ),
    ],
  );
}

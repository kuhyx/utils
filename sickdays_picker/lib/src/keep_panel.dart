import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sickdays/sickdays.dart';
import 'package:sickdays_picker/src/day_block.dart';
import 'package:sickdays_picker/src/locker_icons.dart';
import 'package:sickdays_picker/src/sick_day_writer.dart';

/// A check box per locker for one day, and the buttons that write them.
///
/// On is "this locker still applies" and off is "it stands down"; a normal day
/// starts with all off. The panel opens no window, route or dialog, so a lock
/// app can put it on its own full screen.
class KeepPanel extends StatefulWidget {
  /// The panel of [day].
  const KeepPanel({
    required this.day,
    required this.writer,
    required this.onSaved,
    this.onCancel,
    super.key,
  });

  /// The day to mark, change or clear.
  final Day day;

  /// Writes to the pool; the program has one.
  final SickDayWriter writer;

  /// Called after each write that went through, with the day as it is now.
  ///
  /// It gets null when the boxes were saved unchanged: nothing was written.
  /// A refused write is an icon in the panel, and this is not called.
  final ValueChanged<SickDay?> onSaved;

  /// Adds a button that calls it.
  final VoidCallback? onCancel;

  @override
  State<KeepPanel> createState() => _KeepPanelState();
}

class _KeepPanelState extends State<KeepPanel> {
  bool _loaded = false;
  bool _isSick = false;
  bool _writing = false;
  Set<Locker> _stored = const {};
  Set<Locker> _keep = {};

  /// Why this day has no buttons.
  DayBlock? _closed;

  /// Why the last write did not go through.
  DayBlock? _refusal;

  SickDays get _days => widget.writer.days;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(KeepPanel old) {
    super.didUpdateWidget(old);
    if (old.day == widget.day) return;
    _loaded = false;
    _refusal = null;
    unawaited(_load());
  }

  Future<void> _load() async {
    final day = widget.day;
    final isSick = await _days.isSickDay(day);
    final kept = await _days.keptLockers(day);
    final closed = day < _days.pool.today
        ? DayBlock.past
        : isSick
        ? null
        : await DayBlock.ofFreeDay(_days, day);
    if (!mounted || day != widget.day) return;
    setState(() {
      _loaded = true;
      _isSick = isSick;
      _stored = kept;
      _keep = {...kept};
      _closed = closed;
    });
  }

  Future<void> _write(Future<SickDay> Function() action) async {
    final onSaved = widget.onSaved;
    setState(() => _writing = true);
    final (:entry, :block) = await widget.writer.write(action);
    if (mounted) {
      setState(() {
        _writing = false;
        _refusal = block;
      });
    }
    // Also when the panel is gone: the day did change.
    if (entry != null) onSaved(entry);
  }

  Future<void> _mark() => _write(() => _days.add(widget.day, keep: {..._keep}));

  Future<void> _clear() => _write(() => _days.remove(widget.day));

  Future<void> _save() async {
    // A write without a change would only make every device sync.
    if (setEquals(_keep, _stored)) return widget.onSaved(null);
    await _write(() => _days.setKept(widget.day, {..._keep}));
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const SizedBox.shrink();
    final block = _refusal ?? _closed;
    return AppCard(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpacing.sm,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.sm,
            children: [
              Icon(
                _isSick ? Icons.sick_outlined : Icons.sentiment_satisfied,
                semanticLabel: _isSick ? 'Sick day' : 'Normal day',
                color: sickColor,
              ),
              Text(
                '${widget.day}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ],
          ),
          for (final locker in Locker.values) _box(locker),
          if (block != null)
            Icon(
              block.icon,
              color: block.colorIn(context),
              semanticLabel: block.name,
            ),
          if (_closed == null || widget.onCancel != null) _buttons(),
        ],
      ),
    );
  }

  Widget _box(Locker locker) => MergeSemantics(
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpacing.lg,
      children: [
        Icon(locker.icon, semanticLabel: locker.name),
        Checkbox(
          key: ValueKey('keep-${locker.name}'),
          value: _keep.contains(locker),
          onChanged: _closed != null || _writing
              ? null
              : (on) => setState(
                  () => on! ? _keep.add(locker) : _keep.remove(locker),
                ),
        ),
      ],
    ),
  );

  Widget _buttons() => Wrap(
    spacing: AppSpacing.sm,
    children: [
      if (_closed == null)
        FilledButton(
          key: ValueKey(_isSick ? 'save' : 'mark'),
          onPressed: _writing ? null : (_isSick ? _save : _mark),
          child: Icon(
            Icons.check,
            semanticLabel: _isSick ? 'Save' : 'Mark sick',
          ),
        ),
      if (_closed == null && _isSick)
        TextButton(
          key: const ValueKey('clear'),
          style: AppButton.tinted(AppButtonTone.danger),
          onPressed: _writing ? null : _clear,
          child: const Icon(
            Icons.delete_outline,
            semanticLabel: 'Clear the sick day',
          ),
        ),
      if (widget.onCancel case final cancel?)
        TextButton(
          key: const ValueKey('cancel'),
          onPressed: cancel,
          child: const Icon(Icons.close, semanticLabel: 'Close'),
        ),
    ],
  );
}

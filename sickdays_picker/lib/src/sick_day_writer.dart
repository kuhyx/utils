import 'dart:async';

import 'package:sickdays/sickdays.dart';
import 'package:sickdays_picker/src/day_block.dart';

/// The day as it was written, or why it was not.
typedef WriteResult = ({SickDay? entry, DayBlock? block});

/// Writes to the pool, one write at a time, and syncs after each.
///
/// Hold one per program. A sync reads the pool, waits for the network and
/// writes the merged pool back, so a write in between could be lost. A write
/// that finds a sync running is refused instead.
class SickDayWriter {
  /// A writer to the pool of [days].
  ///
  /// [sync] sends the pool to the other devices, by default over the network.
  SickDayWriter(this.days, {Future<void> Function()? sync})
    : _send = sync ?? days.pool.syncQuietly;

  /// The pool.
  final SickDays days;

  final Future<void> Function() _send;

  Completer<void>? _work;

  /// Whether a write or the sync after it is running.
  bool get isBusy => _work != null;

  /// Completes when nothing runs: await it before the program ends.
  Future<void> get idle => _work?.future ?? Future.value();

  /// Runs [action], then starts a sync that nobody has to wait for.
  ///
  /// It never throws an exception: a refusal is a [DayBlock] in the result.
  Future<WriteResult> write(Future<SickDay> Function() action) async {
    if (isBusy) return (entry: null, block: DayBlock.busy);
    _work = Completer<void>();
    var written = false;
    try {
      final entry = await action();
      written = true;
      return (entry: entry, block: null);
    } on Exception catch (error) {
      days.pool.log('sick-day write refused: $error');
      return (entry: null, block: DayBlock.refused);
    } finally {
      if (written) {
        unawaited(_sync());
      } else {
        _finish();
      }
    }
  }

  Future<void> _sync() async {
    try {
      await _send();
    } on Exception catch (error) {
      days.pool.log('sick-day sync failed: $error');
    } finally {
      _finish();
    }
  }

  void _finish() {
    _work?.complete();
    _work = null;
  }
}

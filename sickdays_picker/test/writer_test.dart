import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sickdays_picker/sickdays_picker.dart';

import 'support.dart';

void main() {
  const day = Day(2026, 10, 22);

  test('a write during a sync is refused, and possible after it', () async {
    final home = Home()..network = Completer();
    final first = await home.writer.write(() => home.days.add(day));
    expect(first.entry?.isSick, isTrue);

    final second = await home.writer.write(() => home.days.remove(day));
    expect(second, (entry: null, block: DayBlock.busy));
    expect(await home.days.isSickDay(day), isTrue);

    home.network.complete();
    await home.writer.idle;
    final third = await home.writer.write(() => home.days.remove(day));
    expect(third.entry?.isSick, isFalse);
  });

  test('a refused write starts no sync and says why in the log', () async {
    final home = Home()..network = Completer();
    const past = Day(2026, 10, 19);
    final result = await home.writer.write(() => home.days.add(past));
    expect(result, (entry: null, block: DayBlock.refused));
    expect(home.writer.isBusy, isFalse);
    expect(home.log.single, contains('already passed'));
  });

  test('a failed sync frees the writer', () async {
    final home = Home()..network = Completer();
    await home.writer.write(() => home.days.add(day));
    home.network.completeError(const FormatException('no network'));
    await home.writer.idle;
    expect(home.writer.isBusy, isFalse);
    expect(home.log.last, contains('no network'));
  });

  test('a bug in the write still frees the writer', () async {
    final home = Home();
    await expectLater(
      home.writer.write(() => throw StateError('bug')),
      throwsStateError,
    );
    expect(home.writer.isBusy, isFalse);
  });
}

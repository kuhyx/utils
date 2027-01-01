@TestOn('vm')
library;

import 'dart:async';

import 'package:rtdb_relay_dart/rtdb_relay_pc.dart';
import 'package:test/test.dart';

import 'support/live_rtdb.dart';

const _node = 'tutor/v1-e2e/presence/workers/pc';

void main() {
  late LiveRtdb fake;
  late RtdbClient db;
  setUp(() async {
    fake = await LiveRtdb.start();
    db = fake.tutorClient();
  });
  tearDown(() async {
    db.close();
    await fake.close();
  });

  test('it beats until it is stopped', () async {
    final waits = <Duration>[];
    final stop = Completer<void>();
    await beatForever(
      db,
      'pc',
      '1.0',
      sleep: (wait) async {
        waits.add(wait);
        if (waits.length == 2) stop.complete();
      },
      until: stop.future,
    );
    expect(waits, [kBeat, kBeat]);
    expect(fake.log, ['PUT $_node', 'PUT $_node']);
    // The time is clear, the rest is sealed.
    final raw = fake.at(_node)! as Map<String, Object?>;
    expect(raw['beat'], fake.serverTime);
    expect('$raw', isNot(contains('version')));
    final beat = (await db.get(_node))! as Map<String, Object?>;
    expect(beat.keys, unorderedEquals(['beat', 'host', 'version']));
    expect(beat['version'], '1.0');
  });

  test('a stop does not wait for the next beat', () async {
    final stop = Completer<void>();
    final beating = beatForever(db, 'pc', '1', until: stop.future);
    await eventually(() => fake.log.isNotEmpty);
    stop.complete();
    await beating.timeout(const Duration(seconds: 10));
  });

  test('a failed beat ends it', () {
    fake.broken.add('PUT $_node');
    expect(beatForever(db, 'pc', '1'), throwsA(isA<Exception>()));
  });
}

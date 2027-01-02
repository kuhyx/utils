import 'package:rtdb_relay_dart/rtdb_relay_pc.dart';
import 'package:rtdb_relay_dart/rtdb_relay_testing.dart';
import 'package:test/test.dart';

void main() {
  late LiveRtdb live;
  late RtdbClient client;

  setUp(() async {
    live = await LiveRtdb.start();
    addTearDown(live.close);
    client = live.client(
      RelayLayout('app/v1', clear: const ['meta'], units: const {}),
    );
  });

  test('a merge keeps the rest and a null removes its key', () async {
    await client.put('a', {
      'x': 1,
      'y': 2,
      'none': null,
      'empty': <String, Object?>{},
    });
    expect(live.at('a'), {'x': 1, 'y': 2});
    await client.patch('a', {'y': null, 'z/deep': kServerTime});
    expect(live.at('a'), {
      'x': 1,
      'z': {'deep': live.serverTime},
    });
    await client.patch('a', {'x': null, 'z': null});
    expect(live.root, isNull);
  });

  test('a stream gets a merge as one event', () async {
    final events = <RtdbEvent>[];
    final sub = RtdbStream(client).listen('a').listen(events.add);
    addTearDown(sub.cancel);
    await eventually(() => events.whereType<RtdbPut>().isNotEmpty);
    await client.patch('a/b', {'c': 1, 'd': null});
    await eventually(() => events.whereType<RtdbPatch>().isNotEmpty);
    final patch = events.whereType<RtdbPatch>().single;
    expect(patch.path, '/b');
    expect(patch.data, {'c': 1, 'd': null});
  });

  test('a read takes the keys from a first one', () async {
    await client.put('a', {'k1': 1, 'k2': 2, 'k3': 3});
    expect(await client.get('a', query: keyRangeQuery('k2')), {
      'k2': 2,
      'k3': 3,
    });
    expect(await client.keys('a'), ['k1', 'k2', 'k3']);
  });

  test('a request made to fail changes nothing', () async {
    live.failing['PUT a'] = 500;
    await expectLater(
      client.put('a', 1),
      throwsA(isA<RtdbError>().having((e) => e.status, 'status', 500)),
    );
    expect(live.root, isNull);
  });

  test('a name that the address has to quote is stored as it is', () async {
    await client.put('a/żuk', {'b': 1});
    expect(live.at('a'), {
      'żuk': {'b': 1},
    });
    expect(await client.get('a/żuk/b'), 1);
  });
}

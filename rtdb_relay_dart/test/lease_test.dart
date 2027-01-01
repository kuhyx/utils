@TestOn('vm')
library;

import 'package:rtdb_relay_dart/rtdb_relay_pc.dart';
import 'package:test/test.dart';

import 'support/e2e_fixture.dart';
import 'support/live_rtdb.dart';

const node = 'tutor/v1-e2e/requests/$testRid';
const claim = '$node/claim';
const req = '$node/req';
final epoch = DateTime.fromMillisecondsSinceEpoch(1000);

void main() {
  late LiveRtdb fake;
  late RtdbClient db;
  final lines = <String>[];

  Lease lease([String worker = 'pc']) => Lease(
    db,
    testRid,
    worker,
    clock: () => epoch,
    log: (level, message) => lines.add('$level $message'),
  );

  setUp(() async {
    lines.clear();
    fake = await LiveRtdb.start();
    db = fake.tutorClient();
    await db.put(req, {'kind': 'echo', 'created': 1, 'body': <String, int>{}});
    fake.log.clear();
  });
  tearDown(() async {
    db.close();
    await fake.close();
    expect(lines.join('\n'), isNot(contains(token)));
  });

  test('a rid is a ULID; a claim can be taken when it is over', () {
    expect(isValidRid(testRid), isTrue);
    for (final bad in ['../x', '', '${testRid}0', '$testRid\n']) {
      expect(isValidRid(bad), isFalse, reason: bad);
    }
    expect(isClaimable(null, epoch), isTrue);
    expect(isClaimable({'lease_until': 999}, epoch), isTrue);
    expect(isClaimable({'lease_until': 2000, 'by': 'x'}, epoch), isFalse);
    expect(
      isClaimable({'lease_until': 2000, 'by': 'me'}, epoch, own: 'me'),
      isTrue,
    );
    expect(isClaimable({'lease_until': '?'}, epoch), isTrue);
  });

  test('take counts the attempt, renew moves the phase twice', () async {
    fake.write(claim, {'attempt': 2, 'lease_until': 0});
    final held = lease();
    expect(await held.take(), isTrue);
    expect(fake.at(claim), {
      'by': 'pc',
      'lease_until': 301000,
      'attempt': 3,
      'phase': 'claimed',
      'at': 1000,
    });
    await held.renew('running');
    await held.renew('done');
    expect(fake.at('$claim/phase'), 'done');
    expect(lines, isEmpty);
  });

  test('a lost claim and a network error in a renewal are logged', () async {
    final held = lease();
    await held.take();
    fake.broken.add('PUT $claim');
    await held.renew('running');
    expect(lines.single, startsWith('WARNING could not renew'));
    fake.broken.clear();
    fake.write(claim, {'by': 'other', 'lease_until': 9000000000000000});
    await held.renew();
    expect(lines.last, contains('lost to another writer'));
    expect(fake.at('$claim/by'), 'other');
    expect(await lease().take(), isFalse);
  });

  test('a race for the claim has one winner', () async {
    fake.write(claim, {'attempt': 'x'});
    fake.before['PUT $claim'] = () => fake.write(claim, {'by': 'other'});
    final racer = lease();
    expect(await racer.take(), isFalse);
    expect(racer.attempt, 1);
    expect(lines.single, contains('claimed $testRid first'));
  });

  test('a request withdrawn before the claim does not run', () async {
    fake.before['PUT $claim'] = () => fake.write(node, null);
    expect(await lease().take(), isFalse);
    expect(fake.at(node), isNull, reason: 'no orphan claim');
  });

  test('a claim makes the delete of the client fail', () async {
    final seen = await db.getTagged(node);
    expect(await lease().take(), isTrue);
    expect((await db.deleteIfMatch(node, seen.etag)).ok, isFalse);
    expect(fake.at(req), isNotNull);
  });

  for (final previous in [
    null,
    {'by': 'pc', 'lease_until': 9000000000000000},
  ]) {
    test('a failed read back frees the claim ($previous)', () async {
      if (previous != null) fake.write(claim, previous);
      fake.broken.add('GET $req');
      expect(await lease().take(), isFalse);
      expect(fake.at(claim), isNull);
      fake.broken.clear();
      expect(await lease('other').take(), isTrue);
    });
  }

  for (final method in ['GET', 'DELETE']) {
    test(
      'a failed release ($method) still refuses; the worker resumes',
      () async {
        fake.broken.add('GET $req');
        fake.before['GET $req'] = () => fake.broken.add('$method $claim');
        expect(await lease().take(), isFalse);
        expect(fake.at('$claim/by'), 'pc');
        fake.broken.clear();
        final resumed = lease();
        expect(await resumed.take(), isTrue);
        expect(resumed.attempt, 2);
      },
    );
  }

  test('a release leaves the claim of another worker', () async {
    final theirs = {'by': 'other', 'lease_until': 9000000000000000};
    fake.before['GET $req'] = () => fake.write(node, {'claim': theirs});
    expect(await lease().take(), isFalse);
    expect(fake.at(claim), theirs);
  });

  test('a won claim costs three requests', () async {
    await lease().take();
    expect(fake.log, ['GET $claim', 'PUT $claim', 'GET $req']);
  });

  test('a claim that cannot be read throws', () {
    fake.broken.add('GET $claim');
    expect(lease().take(), throwsA(isA<RtdbError>()));
  });
}

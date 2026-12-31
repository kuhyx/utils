/// Request ids and the claim lease on `requests/{rid}/claim`.
///
/// The claim node is `{"by", "lease_until", "attempt", "phase", "at"}` (ms),
/// the format of the Python workers. One [Lease] per request is the only
/// writer of its claim: it holds the current ETag, so its renewals never race
/// each other into a 412.
library;

import 'package:rtdb_relay_dart/src/relay_log.dart';
import 'package:rtdb_relay_dart/src/rtdb_client.dart';

/// How long a claim holds without a renewal.
const Duration kLease = Duration(minutes: 5);

/// How often a running request renews its claim.
const Duration kRenew = Duration(seconds: 60);

final RegExp _rid = RegExp(r'^[0-9A-HJKMNP-TV-Z]{26}$');

/// Whether [rid] is a ULID (the only keys a path is built from).
bool isValidRid(String rid) => _rid.hasMatch(rid);

/// Whether a worker may take a request with this [claim]: there is none, its
/// lease ran out, or it is by [own] (a dead process of this worker).
///
/// The caller has checked that there is no result.
bool isClaimable(Object? claim, DateTime now, {String own = ''}) {
  if (claim is! Map) return true;
  if (own.isNotEmpty && claim['by'] == own) return true;
  final lease = claim['lease_until'];
  return lease is! num || lease < now.millisecondsSinceEpoch;
}

/// A claim this worker holds: attempt number, phase and current ETag.
class Lease {
  /// Not yet taken; see [take]. [db] is the sealed client.
  new(
    this.db,
    this.rid,
    this.worker, {
    DateTime Function()? clock,
    this.log = logToStderr,
  }) : _clock = clock ?? DateTime.now;

  /// The sealed client.
  final RtdbClient db;

  /// The request.
  final String rid;

  /// The name of this worker, in `by`.
  final String worker;

  /// Where a lost race is reported.
  final RelayLog log;

  final DateTime Function() _clock;
  String _etag = '';

  /// Which try this is; 1 for the first.
  int attempt = 0;

  /// What the worker does now, for the client to show.
  String phase = 'claimed';

  /// The claim node, from the database root.
  String get path => '${db.layout.root}/requests/$rid/claim';

  Map<String, Object?> _node() {
    final now = _clock();
    return {
      'by': worker,
      'lease_until': now.add(kLease).millisecondsSinceEpoch,
      'attempt': attempt,
      'phase': phase,
      'at': now.millisecondsSinceEpoch,
    };
  }

  /// Claims the request and checks that it still exists.
  ///
  /// False: another worker holds it, the race was lost, the client withdrew
  /// it, or that could not be checked. The caller must not run it then.
  ///
  /// A client withdraws an unclaimed request by deleting the whole node on
  /// that node's ETag. Once the claim is written that delete fails, but one
  /// that landed before it leaves no trace in the claim node (null is
  /// claimable), so `req` is read back after the claim is won.
  Future<bool> take() async {
    final current = await db.getTagged(path);
    if (!isClaimable(current.value, _clock(), own: worker)) return false;
    final before = switch (current.value) {
      {'attempt': final int n} => n,
      _ => 0,
    };
    attempt = before + 1;
    final claimed = await db.putIfMatch(path, _node(), current.etag);
    if (!claimed.ok) {
      log('WARNING', 'another worker claimed $rid first');
      return false;
    }
    _etag = claimed.etag ?? '';
    if (await _stillRequested()) return true;
    await _release(claimed.value);
    return false;
  }

  /// Whether `req` is surely there (false when it cannot be read).
  ///
  /// Raw and shallow: a sealed or large body is neither opened nor fetched.
  Future<bool> _stillRequested() async {
    final Object? req;
    try {
      req = await db.raw().get(
        '${db.layout.root}/requests/$rid/req',
        query: {'shallow': 'true'},
      );
    } on RtdbError catch (error) {
      log('WARNING', 'not running $rid, cannot check it: ${error.message}');
      return false;
    }
    if (req == null) log('WARNING', '$rid was withdrawn before it was claimed');
    return req != null;
  }

  /// Deletes the claim if it is still [written], the one of [take].
  ///
  /// A failure is only logged: the lease runs out, and this worker may claim
  /// it again before that.
  Future<void> _release(Object? written) async {
    try {
      final now = await db.getTagged(path);
      if (_sameClaim(now.value, written)) {
        await db.deleteIfMatch(path, now.etag);
      }
    } on RtdbError catch (error) {
      log('WARNING', 'could not release the claim on $rid: ${error.message}');
    }
  }

  static bool _sameClaim(Object? a, Object? b) =>
      a is Map &&
      b is Map &&
      a.length == b.length &&
      a.entries.every((e) => b[e.key] == e.value);

  /// Extends the lease, and moves to [phase] when given.
  ///
  /// A lost race and a network error are only logged: the work goes on, and
  /// its answer is worth more than the claim.
  Future<void> renew([String? phase]) async {
    if (phase != null) this.phase = phase;
    try {
      final renewed = await db.putIfMatch(path, _node(), _etag);
      if (renewed.ok) {
        _etag = renewed.etag ?? '';
      } else {
        log('WARNING', 'claim on $rid lost to another writer');
      }
    } on RtdbError catch (error) {
      log('WARNING', 'could not renew the claim on $rid: ${error.message}');
    }
  }
}

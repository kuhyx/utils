/// Decides which of the lock apps may hold the screen.
///
/// Two rules carry it. The kernel proves that an app lives, by the lock on its
/// claim. And a rank never weakens the lock: an app gives way only to one that
/// locks at least as firmly, else starting the weaker one would be a way out.
library;

import 'dart:io';
import 'dart:math';

import 'package:gatelock/src/claims.dart';
import 'package:gatelock/src/gate_log.dart';
import 'package:gatelock/src/posix.dart';

/// First you wake up.
const int kRankWakeAlarm = 300;

/// Then you work out.
const int kRankScreenLocker = 200;

/// Then come the evening gates.
const int kRankEveningGate = 150;

/// Then you eat.
const int kRankDietGuard = 100;

const _holderName = 'holder.lock';

/// Why an app may lock or not.
enum VerdictReason {
  /// No app of a higher rank is there.
  clear,

  /// A higher one is there and locks at least as firmly.
  outranked,

  /// A higher one is there, but it is weaker, so this one locks anyway.
  weakerIncumbentArmedAnyway,
}

/// The answer of [Arbiter.evaluate].
class ArbiterVerdict {
  /// Makes an answer.
  const new({required this.reason, this.blockedBy});

  /// Whether this app may lock.
  bool get mayArm => reason != VerdictReason.outranked;

  /// The higher app, if there is one.
  final Claim? blockedBy;

  /// Why.
  final VerdictReason reason;
}

/// [moment] as Python's `datetime.isoformat` writes it in UTC.
String utcIsoText(DateTime moment) {
  final text = moment.toUtc().toIso8601String().replaceFirst('Z', '');
  final dot = text.indexOf('.');
  final (whole, part) = (text.substring(0, dot), text.substring(dot + 1));
  final micros = part.padRight(6, '0');
  return micros == '000000' ? '$whole+00:00' : '$whole.$micros+00:00';
}

/// A random name, as Python's `uuid4().hex`.
String newInstanceId() {
  final random = Random.secure();
  final bytes = [for (var i = 0; i < 16; i++) random.nextInt(256)];
  bytes[6] = bytes[6] & 0x0f | 0x40;
  bytes[8] = bytes[8] & 0x3f | 0x80;
  return [for (final byte in bytes) byte.toRadixString(16).padLeft(2, '0')]
      .join();
}

/// Publishes the claim of this app and says if it may lock.
class Arbiter {
  /// Prepares the claim of [app]; nothing is written yet.
  new(
    String app,
    int rank, {
    required String grab,
    required bool disableVt,
    Directory? runtimeDir,
    this.warn = warnOnStderr,
  }) : _root = runtimeDir ?? defaultRuntimeDir(),
       _claim = Claim(
         app: app,
         rank: rank,
         pid: pid,
         started: utcIsoText(DateTime.now()),
         grab: grab,
         disableVt: disableVt,
         instanceId: newInstanceId(),
       );

  /// Where trouble is reported.
  final GateLog warn;

  final Directory _root;
  Claim _claim;
  LockableFile? _claimFile;
  LockableFile? _holderFile;

  Directory get _folder => Directory('${_root.path}/$kClaimsFolder');
  String get _holderPath => '${_root.path}/$_holderName';
  late final String _claimPath =
      '${_folder.path}/'
      '${'${_claim.rank}'.padLeft(4, '0')}-${_claim.pid}-'
      '${_claim.instanceId}.json';

  /// The claim of this app.
  Claim get claim => _claim;

  /// Whether this app has the lock of the screen.
  bool get holdsScreen => _holderFile != null;

  /// Writes and locks the claim, so that others see this app lives.
  void publish() {
    // A reader that comes between the open and the lock takes the new claim
    // for a dead one and deletes it; so look again and write it once more.
    for (var tries = 0; _claimFile == null && tries < 5; tries++) {
      final file = _write(_folder, _claimPath);
      if (file != null && !file.isStillNamed) {
        file.close();
      } else {
        _claimFile = file;
      }
    }
    if (_claimFile == null) {
      warn('could not lock own claim $_claimPath; continuing unpublished');
    }
  }

  /// Null when another holds the lock; an error when the disk refuses.
  LockableFile? _write(Directory folder, String path) {
    folder.createSync(recursive: true);
    // Opening must not empty the file: the text in it may be of the holder.
    final file = LockableFile.open(path, create: true);
    if (file == null) throw FileSystemException('Cannot open', path);
    if (!file.tryLock()) {
      file.close();
      return null;
    }
    if (!file.replace(_claim.toJson())) {
      file.close();
      throw FileSystemException('Cannot write', path);
    }
    return file;
  }

  /// Notes whether the input is really grabbed now. Never throws.
  void setGrabHeld({required bool held}) {
    if (_claim.grabHeld == held) return;
    _claim = _claim.withGrabHeld(held: held);
    for (final file in [?_claimFile, ?_holderFile]) {
      // In place: a new file would have no lock and would look dead.
      if (!file.overwrite(_claim.toJson())) {
        warn('could not rewrite claim file in place: ${file.path}');
      }
    }
  }

  /// Every claim whose process lives.
  List<Claim> live() => liveClaims(_folder);

  /// Whether this app may lock.
  ArbiterVerdict evaluate() {
    final higher = live().where(
      (other) =>
          other.instanceId != _claim.instanceId && other.rank > _claim.rank,
    );
    if (higher.isEmpty) {
      return const ArbiterVerdict(reason: VerdictReason.clear);
    }
    final winner = higher.first;
    if (winner.isAtLeastAsStrongAs(_claim)) {
      return ArbiterVerdict(reason: VerdictReason.outranked, blockedBy: winner);
    }
    warn(
      '${winner.app} (rank ${winner.rank}) outranks ${_claim.app} '
      '(rank ${_claim.rank}) but locks more weakly (grab=${winner.grab} '
      'vt=${winner.disableVt} vs grab=${_claim.grab} vt=${_claim.disableVt}); '
      'arming anyway rather than letting rank weaken the lock',
    );
    return ArbiterVerdict(
      reason: VerdictReason.weakerIncumbentArmedAnyway,
      blockedBy: winner,
    );
  }

  /// Takes the lock of the screen; false when another app has it.
  bool acquireHolder() {
    _holderFile ??= _write(_root, _holderPath);
    return _holderFile != null;
  }

  /// The claim of the app that has the screen, if any.
  Claim? describeHolder() =>
      _holderFile != null ? _claim : readClaimIfHeld(_holderPath);

  /// Gives back only the screen; the claim stays.
  void dropHolder() {
    _holderFile?.close();
    _holderFile = null;
  }

  /// Gives back the screen and the claim, at every clean end.
  void release() {
    dropHolder();
    _claimFile?.close();
    _claimFile = null;
    try {
      File(_claimPath).deleteSync();
    } on FileSystemException {
      // It was never published, or a reader has deleted it.
    }
  }
}

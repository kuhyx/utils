/// The claim an app publishes while it holds the screen, and how to read one.
///
/// A claim is a small JSON file that its process keeps open and locked for as
/// long as it lives. Who can take the lock of a claim has the proof that its
/// owner is dead; the text of the file is never asked.
library;

import 'dart:convert';
import 'dart:io';

import 'package:gatelock/src/posix.dart';
import 'package:python_compat/python_compat.dart';

/// The folder of the claims in the runtime folder.
const String kClaimsFolder = 'claims';

/// How firmly a kind of grab locks; an unknown kind is the weakest.
int grabStrength(String grab) => switch (grab) {
  'global' => 2,
  'local' => 1,
  _ => 0,
};

/// What one app declares: it wants to hold the screen.
class Claim {
  /// Makes a claim; [released] is for an agent release only.
  const new({
    required this.app,
    required this.rank,
    required this.pid,
    required this.started,
    required this.grab,
    required this.disableVt,
    required this.instanceId,
    this.grabHeld = false,
    this.released = '',
  });

  /// Reads the text of a claim file; null when it is unusable.
  ///
  /// A half-written file must never keep a locker from locking.
  static Claim? fromJson(String text) {
    final Object? raw;
    try {
      raw = pythonJsonDecode(text);
    } on FormatException {
      return null;
    }
    if (raw is! Map<String, Object?>) return null;
    const needed = [
      'app', 'rank', 'pid', 'started', 'grab', 'disable_vt', 'instance_id', //
    ];
    if (!needed.every(raw.containsKey)) return null;
    final (rank, pid) = (_int(raw['rank']), _int(raw['pid']));
    if (rank == null || pid == null) return null;
    final grab = pythonStrOf(raw['grab']);
    return Claim(
      app: pythonStrOf(raw['app']),
      rank: rank,
      pid: pid,
      started: pythonStrOf(raw['started']),
      grab: grab,
      disableVt: _truth(raw['disable_vt']),
      instanceId: pythonStrOf(raw['instance_id']),
      // Writers before 0.11 had no such key: trust the grab they declare.
      grabHeld: raw.containsKey('grab_held')
          ? _truth(raw['grab_held'])
          : grab != 'none',
      released: raw.containsKey('released') ? pythonStrOf(raw['released']) : '',
    );
  }

  /// The name of the app.
  final String app;

  /// Its place in the order; the highest wins.
  final int rank;

  /// Its process.
  final int pid;

  /// When it was made, in UTC, so that the texts sort by time.
  final String started;

  /// `none`, `local` or `global`.
  final String grab;

  /// Whether it blocks the switch to a text console.
  final bool disableVt;

  /// Names the arbiter: one process may have two of them.
  final String instanceId;

  /// Whether the input is really grabbed now.
  final bool grabHeld;

  /// In an agent release: the [instanceId] of the lock that steps back.
  final String released;

  /// The text of the claim file.
  String toJson() => pythonJsonEncode({
    'app': app,
    'rank': rank,
    'pid': pid,
    'started': started,
    'grab': grab,
    'disable_vt': disableVt,
    'instance_id': instanceId,
    'grab_held': grabHeld,
    if (released.isNotEmpty) 'released': released,
  });

  /// This claim with another [grabHeld].
  Claim withGrabHeld({required bool held}) => Claim(
    app: app,
    rank: rank,
    pid: pid,
    started: started,
    grab: grab,
    disableVt: disableVt,
    instanceId: instanceId,
    grabHeld: held,
    released: released,
  );

  /// Whether this one locks at least as firmly as [other], in both ways.
  bool isAtLeastAsStrongAs(Claim other) =>
      grabStrength(grab) >= grabStrength(other.grab) &&
      (disableVt || !other.disableVt);

  /// Highest rank first, then the oldest, then the lowest pid.
  int compareTurn(Claim other) {
    if (rank != other.rank) return other.rank.compareTo(rank);
    final age = started.compareTo(other.started);
    return age != 0 ? age : pid.compareTo(other.pid);
  }
}

/// Python's `int(value)`; null where it raises. Past 64 bits it is the limit.
int? _int(Object? value) => switch (value) {
  final int number => number,
  final BigInt number => number.toInt(),
  final double number => number.isFinite ? number.truncate() : null,
  true => 1,
  false => 0,
  final String text => _intOfText(pythonStrip(text)),
  _ => null,
};

final _digits = RegExp(r'^[+-]?[0-9]+(?:_[0-9]+)*$');

int? _intOfText(String text) => _digits.hasMatch(text)
    ? BigInt.parse(text.replaceAll('_', '')).toInt()
    : null;

/// Python's `bool(value)`.
bool _truth(Object? value) => switch (value) {
  null || false || 0 || '' => false,
  final double number => number != 0,
  final List<Object?> list => list.isNotEmpty,
  final Map<String, Object?> map => map.isNotEmpty,
  _ => true,
};

/// The folder of the claims and of the screen's lock file.
///
/// It is under `XDG_RUNTIME_DIR`, which a restart empties. Without that it is
/// a folder of this user among the temporary files.
Directory defaultRuntimeDir([Map<String, String>? environment]) {
  final env = environment ?? Platform.environment;
  final own = env['GATELOCK_RUNTIME_DIR'] ?? '';
  if (own.isNotEmpty) return Directory(own);
  final session = env['XDG_RUNTIME_DIR'] ?? '';
  if (session.isNotEmpty) return Directory('$session/gatelock');
  // The order of Python's tempfile, so that both twins meet in one folder.
  final temporary =
      [
        for (final name in ['TMPDIR', 'TEMP', 'TMP']) env[name] ?? '',
        '/tmp',
        '/var/tmp',
        '/usr/tmp',
      ].firstWhere(
        (path) => path.isNotEmpty && canWriteIn(path),
        orElse: () => '.',
      );
  return Directory('$temporary/gatelock-${userId()}');
}

/// Every claim in [folder] whose process lives, in the order of their turns.
///
/// The files of dead owners are deleted on the way.
List<Claim> liveClaims(Directory folder) {
  final List<String> paths;
  try {
    paths = [
      for (final entry in folder.listSync(followLinks: false))
        if (entry.path.endsWith('.json')) entry.path,
    ]..sort();
  } on FileSystemException {
    return const [];
  }
  final found = [for (final path in paths) ?_readIfLive(path)];
  // Dart's sort may swap equal ones, so the place breaks a tie.
  final order = [for (var i = 0; i < found.length; i++) (found[i], i)]
    ..sort((a, b) {
      final turn = a.$1.compareTurn(b.$1);
      return turn != 0 ? turn : a.$2.compareTo(b.$2);
    });
  return List.unmodifiable([for (final (claim, _) in order) claim]);
}

Claim? _readIfLive(String path) => _held(
  path,
  // Between the lock and the delete a new process may take the same name.
  whenFree: (file) {
    if (!file.isStillNamed) return;
    try {
      File(path).deleteSync();
    } on FileSystemException {
      // Another reader was first, or the folder is not ours to change.
    }
  },
);

/// The claim at [path] while a live process holds it, else null.
Claim? readClaimIfHeld(String path) => _held(path);

Claim? _held(String path, {void Function(LockableFile file)? whenFree}) {
  final file = LockableFile.open(path);
  if (file == null) return null;
  try {
    if (file.tryLock()) {
      whenFree?.call(file);
      return null;
    }
    final bytes = file.read();
    return bytes == null ? null : _decode(bytes);
  } finally {
    file.close();
  }
}

Claim? _decode(List<int> bytes) {
  try {
    return Claim.fromJson(utf8.decode(bytes));
  } on FormatException {
    return null;
  }
}

/// Every live claim whose input grab is held right now.
///
/// Root has no `XDG_RUNTIME_DIR`, so root must give the user's [folder]:
/// `/run/user/1000/gatelock/claims`.
List<Claim> heldGrabs([Directory? folder]) => [
  for (final claim in liveClaims(
    folder ?? Directory('${defaultRuntimeDir().path}/$kClaimsFolder'),
  ))
    if (claim.grabHeld && claim.grab != 'none') claim,
];

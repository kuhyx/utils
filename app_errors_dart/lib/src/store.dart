import 'dart:io';

import 'package:app_errors/src/signature.dart';
import 'package:crdt_sync/crdt_sync_io.dart';
import 'package:python_compat/python_compat.dart';

/// Ids of entries remembered, so that none counts twice; the oldest goes.
const int maxSeen = 5000;

/// How many calls of a frozen thread a ticket names, innermost first.
const int _calls = 4;

/// An app name the board accepts.
final RegExp appName = RegExp(r'^[a-z0-9][a-z0-9_-]*$');

final RegExp _repo = RegExp(
  '^[^/$pythonSpaceClass]+/[^/$pythonSpaceClass]+\$',
  unicode: true,
);

/// When an error was marked fixed, and the newest build seen then.
typedef Resolved = ({String at, int build});

/// Everything known about one signature of one app.
class ErrorRecord {
  ErrorRecord._({
    required this.signature,
    required this.repo,
    required this.kind,
    required this.message,
    required this.topFrame,
    required this.route,
    required this.firstSeen,
    required this.lastSeen,
    this.count = 0,
    this.build = 0,
    this.versionName,
    this.longestMs,
    this.last,
    this.resolved,
  });

  /// Reads a record of the state file; throws a [TypeError] on another shape.
  factory ErrorRecord.fromJson(Map<String, Object?> json) => ErrorRecord._(
    signature: json['signature']! as String,
    repo: json['repo']! as String,
    kind: json['kind']! as String,
    message: json['message']! as String,
    topFrame: json['top_frame'] as String?,
    route: json['route'] as String?,
    count: json['count']! as int,
    firstSeen: json['first_seen']! as String,
    lastSeen: json['last_seen']! as String,
    build: json['build']! as int,
    versionName: json['version_name'] as String?,
    longestMs: json['longest_ms'] as int?,
    last: json['last'] as String?,
    resolved: switch (json['resolved']) {
      null => null,
      final Object? row => (
        at: (row! as Map<String, Object?>)['at']! as String,
        build: (row as Map<String, Object?>)['build']! as int,
      ),
    },
  );

  /// The id of its group.
  final String signature;

  /// `owner/name` of the repo.
  final String repo;

  /// The kind of its first report.
  final String kind;

  /// The message with what changes masked.
  final String message;

  /// The first frame of the app.
  final String? topFrame;

  /// The screen it happened on.
  final String? route;

  /// How many reports there were.
  int count;

  /// The time of the first report.
  String firstSeen;

  /// The time of the last report.
  String lastSeen;

  /// The newest build that reported it, 0 if unknown.
  int build;

  /// The version name of [build].
  String? versionName;

  /// The longest wait, for slow waits only.
  int? longestMs;

  /// What the newest report of a freeze says of it.
  String? last;

  /// Set while the error counts as fixed.
  Resolved? resolved;

  /// Counts one more report, made [at].
  void add(Map<String, Object?> entry, String at) {
    count++;
    if (compareByCodePoint(at, firstSeen) < 0) firstSeen = at;
    if (compareByCodePoint(at, lastSeen) > 0) lastSeen = at;
    final reported = _countOf(entry['build']);
    if (reported >= build) {
      build = reported;
      versionName = _textOf(entry['version']) ?? versionName;
    }
    final entryKind = entry['kind'];
    if (entryKind == slowKind) {
      final took = _countOf(entry['durationMs']);
      if (took >= (longestMs ?? 0)) longestMs = took;
    }
    last = _lastOf(entry) ?? last;
    if (resolved case final fixed? when _reopens(fixed, at, reported)) {
      resolved = null;
    }
  }

  /// A newer build brings the error back. If a side does not know its build,
  /// a report made after the fix does.
  static bool _reopens(Resolved fixed, String at, int build) =>
      build != 0 && fixed.build != 0
      ? build > fixed.build
      : compareByCodePoint(at, fixed.at) > 0;

  static String? _lastOf(Map<String, Object?> entry) {
    if (entry['kind'] == overloadKind) return _textOf(entry['error']);
    final stack = entry['kind'] == slowKind
        ? textsOf(entry['stack'])
        : const <String>[];
    if (stack.isEmpty) return null;
    final stalled = _countOf(entry['pcStalledMs']);
    return 'the last one stood at ${stack.take(_calls).join(' < ')}'
        '${stalled == 0 ? '' : ', the PC stood still $stalled ms of it'}';
  }

  String? get _detail {
    final parts = [
      if (kind == slowKind) 'longest wait ${longestMs ?? 0} ms',
      if (route case final route? when route.isNotEmpty) 'route $route',
      if (last case final last? when last.isNotEmpty) last,
    ];
    return parts.isEmpty ? null : parts.join(', ');
  }

  /// The record of the state file.
  Map<String, Object?> toJson() => {
    'signature': signature,
    'repo': repo,
    'kind': kind,
    'message': message,
    'top_frame': topFrame,
    'route': route,
    'count': count,
    'first_seen': firstSeen,
    'last_seen': lastSeen,
    'build': build,
    'version_name': versionName,
    'longest_ms': ?longestMs,
    'last': ?last,
    'resolved': switch (resolved) {
      null => null,
      (:final at, :final build) => {'at': at, 'build': build},
    },
  };

  /// The row of the board: `contracts/app-error.schema.json` there.
  Map<String, Object?> toReport(String app) => {
    'app': app,
    'repo': repo,
    'signature': signature,
    'kind': kind,
    'message': message,
    'top_frame': topFrame,
    'count': count,
    'first_seen': firstSeen,
    'last_seen': lastSeen,
    'build': build,
    'version_name': versionName,
    'detail': _detail,
    'open': resolved == null,
  };
}

int _countOf(Object? value) => value is int && value >= 0 ? value : 0;

String? _textOf(Object? value) =>
    value is String && value.isNotEmpty ? value : null;

/// Every report ever taken in, by app and signature: the one source of truth
/// once the entries of the database and the spool are gone.
class ErrorState {
  /// A state that knows nothing.
  ErrorState() : _seen = {}, _apps = {};

  ErrorState._(this._seen, this._apps);

  /// Reads the state in [file]. One that is missing or that is no state of
  /// this version is empty; a [FormatException] if only its rows are wrong,
  /// so that a run stops before it takes reports in.
  factory ErrorState.load(File file) {
    final Object? json;
    try {
      json = pythonJsonDecode(pythonReadText(file.path) ?? '');
    } on FormatException {
      return ErrorState();
    }
    if (json is! Map<String, Object?> || json['version'] != 1) {
      return ErrorState();
    }
    try {
      return ErrorState._(
        {...(json['seen']! as Map<String, Object?>).cast<String, String>()},
        {
          for (final MapEntry(key: app, value: records)
              in (json['apps']! as Map<String, Object?>).entries)
            app: {
              for (final MapEntry(key: id, value: row)
                  in (records! as Map<String, Object?>).entries)
                id: ErrorRecord.fromJson(row! as Map<String, Object?>),
            },
        },
      );
      // A cast is the check here: the shape is ours.
      // ignore: avoid_catching_errors
    } on TypeError catch (error) {
      throw FormatException('${file.path} is broken: $error');
    }
  }

  final Map<String, String> _seen;
  final Map<String, Map<String, ErrorRecord>> _apps;

  /// Counts the report [raw] of [app]; false if it is none, or seen before.
  ///
  /// A new record takes the repo of the report, else what [repoOf] says.
  bool merge(
    String app,
    String entryId,
    Object? raw, {
    required String Function(String app) repoOf,
  }) {
    if (raw is! Map<String, Object?>) return false;
    final (at, kind) = (_textOf(raw['at']), _textOf(raw['kind']));
    final key = '$app/$entryId';
    if (at == null || kind == null || _seen.containsKey(key)) return false;
    _seen[key] = at;
    while (_seen.length > maxSeen) {
      _seen.remove(_seen.keys.first);
    }
    final signature = Signature.of(raw, app: app);
    (_apps[app] ??= {})
        .putIfAbsent(signature.id, () {
          final repo = _textOf(raw['repo']);
          return ErrorRecord._(
            signature: signature.id,
            repo: repo != null && _repo.hasMatch(repo) ? repo : repoOf(app),
            kind: kind,
            message: signature.message,
            topFrame: topFrame(textsOf(raw['stack']), markOf(raw, app)),
            route: _textOf(raw['route']),
            firstSeen: at,
            lastSeen: at,
          );
        })
        .add(raw, at);
    return true;
  }

  /// Marks an error fixed as of [now]; false if there is no such error.
  bool resolve(String app, String signature, {required String now}) {
    final record = _apps[app]?[signature];
    if (record == null) return false;
    record.resolved = (at: now, build: record.build);
    return true;
  }

  /// Writes the state; a reader never sees half of it.
  Future<void> save(File file) => writePrivateFile(
    file,
    pythonJsonEncode(
      {
        'version': 1,
        'seen': _seen,
        'apps': {
          for (final MapEntry(key: app, value: records) in _apps.entries)
            app: records.map((id, record) => MapEntry(id, record.toJson())),
        },
      },
      indent: 1,
      sortKeys: true,
    ),
  );

  /// The errors of [app] as the board reads them.
  Map<String, Object?> report(String app) => {
    'version': 1,
    'errors': [
      for (final record in [
        ...?_apps[app]?.values,
      ]..sort((a, b) => compareByCodePoint(a.signature, b.signature)))
        record.toReport(app),
    ],
  };

  /// Writes `<app>.json` in [folder] for every app with records.
  Future<void> writeReports(Directory folder) async {
    for (final app in _apps.keys) {
      await writePrivateFile(
        File('${folder.path}/$app.json'),
        pythonJsonEncode(report(app), indent: 1),
      );
    }
  }
}

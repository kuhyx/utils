import 'dart:io';
import 'dart:math';

import 'package:python_compat/python_compat.dart';

/// [path] with a leading `~` as the home folder.
PythonPath expandHome(String path) {
  final home = Platform.environment['HOME'];
  final own = path == '~' || path.startsWith('~/');
  return PythonPath(own && home != null ? '$home${path.substring(1)}' : path);
}

/// One remembered answer.
class Entry {
  /// Creates an entry.
  const Entry(this.version, this._fetchedAt);

  /// Null when the registry had no stable release.
  final String? version;
  final double _fetchedAt;

  static const int _day = 24 * 3600;
  // The first release of a new package ends a "none", so that is short.
  static const int _miss = 10 * 60;

  /// Whether it is young enough to use without asking again.
  bool fresh(String ecosystem) {
    final own = Platform.environment['DEP_FRESHNESS_TTL_SECONDS'] ?? '';
    final set = RegExp(r'^\d+$').hasMatch(own) ? double.parse(own) : 0;
    final slow = const {'gittag', 'gitcommit'}.contains(ecosystem);
    final keep = set > 0 ? set : (slow ? _day : _day ~/ 4);
    final limit = version == null ? min(keep, _miss) : keep;
    return secondsOf(DateTime.now()) - _fetchedAt < limit;
  }
}

/// The answers of the registries, in a file that all repos share.
///
/// The Python twin reads and writes the same file. An old entry is still
/// there: it is the answer when the network is down.
class Cache {
  /// Reads the file; one that is missing or broken is an empty cache.
  Cache({bool empty = false, PythonPath? path}) : _path = path ?? _place() {
    final text = empty ? null : pythonReadText(_path.text);
    // An emptied cache is written even when nothing new is found out.
    _dirty = empty;
    if (text == null) return;
    try {
      if (pythonJsonDecode(text) case final Map<String, Object?> all) {
        for (final MapEntry(:key, :value) in all.entries) {
          if (value is Map<String, Object?>) _data[key] = value;
        }
      }
    } on FormatException {
      return;
    }
  }

  final PythonPath _path;
  final Map<String, Map<String, Object?>> _data = {};
  late bool _dirty;

  static PythonPath _place() {
    final own = Platform.environment['DEP_FRESHNESS_CACHE'] ?? '';
    return expandHome(own.isEmpty ? '~/.cache/dep-freshness' : own) /
        'registry.json';
  }

  /// What is known of [name], however old.
  Entry? get(String ecosystem, String name) {
    final record = _data['$ecosystem/$name'];
    final at = pythonFloatOf(record?['fetched_at']);
    if (record == null || at == null) return null;
    final version = record['version'];
    return Entry(version is String ? version : null, at);
  }

  /// Remembers the answer for [name].
  void put(String ecosystem, String name, String? version) {
    _data['$ecosystem/$name'] = {
      'version': version,
      'fetched_at': secondsOf(DateTime.now()),
    };
    _dirty = true;
  }

  /// Writes the file in one move. A cache that cannot be written costs time in
  /// the next run, nothing else.
  void save() {
    if (!_dirty) return;
    final part = File('${_path.text}.$pid.tmp');
    try {
      part.parent.createSync(recursive: true);
      part
        ..writeAsStringSync(pythonJsonEncode(_data))
        ..renameSync(_path.text);
      _dirty = false;
    } on FileSystemException {
      try {
        part.deleteSync();
      } on FileSystemException {
        return;
      }
    }
  }
}

import 'package:dep_freshness/src/cache.dart';
import 'package:dep_freshness/src/evaluate.dart';
import 'package:dep_freshness/src/models.dart';
import 'package:dep_freshness/src/net.dart';
import 'package:dep_freshness/src/pep440.dart';
import 'package:dep_freshness/src/registries.dart';
import 'package:dep_freshness/src/versions.dart';
import 'package:python_compat/python_compat.dart';

/// Finds the newest version: a fresh entry of the cache, then the registry,
/// then an old entry.
class Resolver {
  /// Creates a resolver.
  Resolver(this.net, this.cache);

  /// Where new answers come from.
  final Net net;

  /// Where the answers are kept.
  final Cache cache;

  /// Why answers are missing or old, one line per lookup.
  final List<String> degraded = [];

  static const int _workers = 8;
  final Set<(String, String)> _failed = {};

  /// Asks for everything in [deps] that is not fresh, eight at a time.
  Future<void> prefetch(List<Dep> deps) async {
    final wanted = {
      for (final dep in deps)
        if (!(cache.get(dep.ecosystem, dep.name)?.fresh(dep.ecosystem) ??
            false))
          (dep.ecosystem, dep.name),
    };
    if (wanted.isEmpty) return;
    final queue = wanted.iterator;
    Future<void> work() async {
      while (queue.moveNext()) {
        final (ecosystem, name) = queue.current;
        try {
          cache.put(ecosystem, name, await fetchLatest(net, ecosystem, name));
        } on Offline catch (error) {
          _failed.add((ecosystem, name));
          degraded.add(error.message);
        } on Exception catch (error) {
          // One odd answer must not end a run of 900 lookups.
          _failed.add((ecosystem, name));
          degraded.add('$ecosystem:$name: $error');
        }
      }
    }

    await Future.wait([for (var i = 0; i < _workers; i++) work()]);
    cache.save();
  }

  /// The newest version of [dep].
  Future<Answer> latest(Dep dep) async {
    final (ecosystem, name) = (dep.ecosystem, dep.name);
    final entry = cache.get(ecosystem, name);
    if (entry != null && entry.fresh(ecosystem)) return Answer(entry.version);
    // A host that was reachable but slow gets one more try, once per package.
    if (_failed.remove((ecosystem, name))) {
      try {
        final version = await fetchLatest(net, ecosystem, name);
        cache.put(ecosystem, name, version);
        return Answer(version);
      } on Exception {
        // The old entry is the answer then.
      }
    }
    return entry == null ? const Answer.unavailable() : Answer(entry.version);
  }

  static const String _installable = 'npm-installable';

  /// The newest npm release up to [ceiling] that pnpm installs: it refuses one
  /// that is younger than a day. Null when that cannot be found out.
  ///
  /// The dates are only in the full document of the registry, up to 16 MB, so
  /// this is asked for a finding only.
  Future<String?> installable(String name, String ceiling) async {
    final key = '$name@$ceiling';
    final entry = cache.get(_installable, key);
    if (entry != null && entry.fresh(_installable)) return entry.version;
    final Object? answer;
    try {
      answer = await net.json(npmUrl(name));
    } on Offline {
      return entry?.version;
    }
    final times = answer is Map ? answer['time'] : null;
    if (times is! Map) return null;
    final limit = secondsOf(DateTime.now()) - 24 * 3600;
    final top = parseVersion(ceiling);
    final version = newestStable([
      for (final MapEntry(key: raw, value: stamp) in times.entries)
        if (raw != 'created' && raw != 'modified')
          if (_published(stamp) case final at? when at < limit)
            if (top == null || _upTo('$raw', top)) '$raw',
    ]);
    cache
      ..put(_installable, key, version)
      ..save();
    return version;
  }

  static double? _published(Object? stamp) {
    final at = DateTime.tryParse(stamp is String ? stamp : '');
    return at == null ? null : secondsOf(at);
  }

  static bool _upTo(String raw, Version top) {
    final version = parseVersion(raw);
    return version != null && version.compareTo(top) <= 0;
  }
}

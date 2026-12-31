import 'package:dep_freshness/src/constraints.dart';
import 'package:dep_freshness/src/models.dart';
import 'package:dep_freshness/src/parse_small.dart';
import 'package:dep_freshness/src/vercmp.dart';
import 'package:dep_freshness/src/versions.dart';

/// The newest version of a package, or that nobody could be asked.
class Answer {
  /// The registry answered.
  const Answer(this.version) : unavailable = false;

  /// Neither the registry nor the cache knows.
  const Answer.unavailable() : version = null, unavailable = true;

  /// Null when there is no stable release.
  final String? version;

  /// Whether nobody could be asked.
  final bool unavailable;
}

/// What the gate has against [dep]; null when it is fine.
Finding? judge(Dep dep, Answer answer) {
  final latest = answer.version;
  if (dep.override) {
    return Finding(
      dep,
      Severity.override,
      latest,
      'an override pins a transitive dependency nothing else '
      'watches; allowlist it or remove it',
    );
  }
  if (latest == null) {
    return Finding(
      dep,
      Severity.unknown,
      null,
      answer.unavailable
          ? 'no network and no cached answer'
          : 'the registry has no stable release for this package',
    );
  }
  return switch (dep.ecosystem) {
    'toolchain' => _toolchain(dep, latest),
    'gitcommit' => _commit(dep, latest),
    'pacman-repo' => _pacman(dep, latest),
    _ => _package(dep, latest),
  };
}

Finding? _package(Dep dep, String latest) {
  final google = googleApiKey(dep.pinned ?? '');
  if (google != null) return _generation(dep, google, latest);
  if (dep.peer) {
    if (satisfies(dep.constraint, latest)) return null;
    return Finding(
      dep,
      Severity.stale,
      latest,
      'the peer range excludes the current $latest',
    );
  }
  final pinned = dep.pinned;
  if (pinned == null) {
    if (!dep.caretOk) {
      return Finding(
        dep,
        Severity.unpinned,
        latest,
        'exact-pin it ($latest) so freshness is checkable',
      );
    }
    final floor = lowerBound(dep.constraint);
    if (floor == null || floor.isEmpty || !behind(floor, latest)) return null;
    return Finding(
      dep,
      Severity.stale,
      latest,
      'range floor $floor is behind latest stable',
    );
  }
  if (behind(pinned, latest)) return Finding(dep, Severity.stale, latest);
  final locked = dep.locked ?? '';
  if (locked.isEmpty || locked == pinned) return null;
  return Finding(
    dep,
    Severity.lockMismatch,
    latest,
    'lockfile resolved $locked, manifest pins $pinned',
  );
}

/// A client of a Google API has releases per generation of that API.
Finding? _generation(Dep dep, GoogleKey pin, String latest) {
  for (final candidate in latest.split(' ')) {
    final key = googleApiKey(candidate);
    if (key == null || key.generation != pin.generation) continue;
    return compareGoogle(key, pin) > 0
        ? Finding(dep, Severity.stale, candidate)
        : null;
  }
  return Finding(
    dep,
    Severity.unknown,
    null,
    'the registry has no ${pin.generation} generation of this client any more',
  );
}

Finding? _toolchain(Dep dep, String latest) {
  final pinned = dep.pinned ?? '';
  if (pinned.isNotEmpty) {
    return behind(pinned, latest) ? Finding(dep, Severity.stale, latest) : null;
  }
  if (dep.constraint == matrix) {
    return Finding(
      dep,
      Severity.unpinned,
      latest,
      'a version MATRIX is not a version: run exactly one '
      '${dep.name}, the newest. Replace the whole matrix with a '
      'single `${dep.name}-version: "${latest.split('.').first}.x"`',
    );
  }
  if (dep.constraint.isEmpty || !dep.caretOk) {
    return Finding(
      dep,
      Severity.unpinned,
      latest,
      'a channel name is not a version: two machines on the same '
      'commit can build with different SDKs',
    );
  }
  // `^3.12.2` is no stale range while it lets 3.13 in.
  if (satisfies(dep.constraint, latest)) return null;
  return Finding(
    dep,
    Severity.stale,
    latest,
    'the constraint excludes the current toolchain $latest',
  );
}

/// A commit is current while a branch ends in it. [heads] has the default
/// branch first: the one to move to.
Finding? _commit(Dep dep, String heads) {
  final all = heads.split(' ');
  final short = all.first.length > 10 ? all.first.substring(0, 10) : all.first;
  final pin = (dep.pinned ?? '').toLowerCase();
  if (pin.isEmpty) {
    return Finding(dep, Severity.unpinned, short, 'pin a commit ($short)');
  }
  if (all.any((head) => head.toLowerCase().startsWith(pin))) return null;
  return Finding(
    dep,
    Severity.stale,
    short,
    'no branch of the source repository points at this commit any '
    'more; a commit pin has no release to wait for',
  );
}

/// A repo serves one version per package. [answer] is `<version> <sha256>`,
/// so the detail can be pasted into the lock.
Finding? _pacman(Dep dep, String answer) {
  final at = answer.indexOf(' ');
  final version = at < 0 ? answer : answer.substring(0, at);
  final sha = at < 0 ? '' : answer.substring(at + 1);
  final fix = 'version=$version${sha.isEmpty ? '' : ' sha256=$sha'}';
  final (pinned, locked) = (dep.pinned ?? '', dep.locked ?? '');
  if (pinned.isEmpty) {
    return Finding(dep, Severity.unpinned, version, 'pin $fix');
  }
  if (vercmp(pinned, version) != 0) {
    return Finding(dep, Severity.stale, version, 'the repo serves $fix');
  }
  if (sha.isEmpty || locked.isEmpty || locked == sha.toLowerCase()) return null;
  return Finding(
    dep,
    Severity.lockMismatch,
    version,
    "lock sha256 $locked != the repo's $sha",
  );
}

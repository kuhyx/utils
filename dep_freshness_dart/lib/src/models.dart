import 'package:python_compat/python_compat.dart';

/// Why a dependency is reported, in the order of the report.
enum Severity {
  /// Pinned below the newest stable release.
  stale('stale', 'behind latest stable'),

  /// No exact version to compare.
  unpinned('unpinned', 'not exact-pinned'),

  /// The lock file has another version than the manifest.
  lockMismatch('lock-mismatch', 'manifest and lockfile disagree'),

  /// A `dependency_overrides` or `resolutions` entry.
  override('override', 'dependency override'),

  /// The newest version could not be found out.
  unknown('unknown', 'could not be determined');

  const Severity(this.text, this.headline);

  /// Its name in the JSON report.
  final String text;

  /// Its title in the report.
  final String headline;
}

/// One dependency as a manifest declares it.
class Dep {
  /// Creates a dependency.
  const Dep({
    required this.ecosystem,
    required this.name,
    required this.constraint,
    required this.path,
    required this.line,
    this.pinned,
    this.locked,
    this.caretOk = false,
    this.override = false,
    this.peer = false,
  });

  /// The registry it comes from, as `pub`, `npm` or `toolchain`.
  final String ecosystem;

  /// Its name in that registry.
  final String name;

  /// The version or range, as written.
  final String constraint;

  /// The manifest.
  final PythonPath path;

  /// The line that declares it; 0 when it was not found.
  final int line;

  /// The exact version, when [constraint] is one.
  final String? pinned;

  /// What the lock file has.
  final String? locked;

  /// Whether a range is allowed here.
  final bool caretOk;

  /// Whether the manifest forces this version on every package.
  final bool override;

  /// A range for the consumer, not a pin of the build.
  final bool peer;

  /// The same pin, declared as an override.
  Dep asOverride() => Dep(
    ecosystem: ecosystem,
    name: name,
    constraint: constraint,
    path: path,
    line: line,
    pinned: pinned,
    override: true,
  );

  /// The key of the allowlist.
  String get label => '$ecosystem:$name';

  /// What the report shows as the version now.
  String get current => pinned?.isNotEmpty ?? false ? pinned! : constraint;
}

/// A dependency that fails the gate.
class Finding {
  /// Creates a finding.
  const Finding(this.dep, this.severity, this.latest, [this.detail = '']);

  /// What fails.
  final Dep dep;

  /// Why it fails.
  final Severity severity;

  /// The newest stable version; null when it is not known.
  final String? latest;

  /// More about the reason; may be empty.
  final String detail;
}

/// One entry of the allowlist.
class Hold {
  /// Creates an entry.
  const Hold({
    required this.ecosystem,
    required this.package,
    required this.pinned,
    required this.reason,
    required this.blockedBy,
    required this.source,
    this.latestKnown,
    this.expires,
  });

  static const String _transitive = 'transitive:';
  static const String _upstream = 'upstream:';

  /// The registry of [package].
  final String ecosystem;

  /// The dependency that may be old.
  final String package;

  /// The version it may stay on.
  final String pinned;

  /// Why, for people.
  final String reason;

  /// What must change first.
  final String blockedBy;

  /// The allowlist it is in.
  final PythonPath source;

  /// The newest version when the entry was written.
  final String? latestKnown;

  /// The last day it holds.
  final String? expires;

  /// The key: the same as the label of its dependency.
  String get label => '$ecosystem:$package';

  /// A named dependency holds the pin.
  bool get transitive => blockedBy.startsWith(_transitive);

  /// The upstream of a fork holds the pin.
  bool get upstream => blockedBy.startsWith(_upstream);

  /// Whether it ends by itself; if not, it needs a date.
  bool get predicate => transitive || upstream;

  /// The `owner/repo` that an `upstream:` entry names.
  String? get upstreamRepo =>
      upstream ? pythonStrip(blockedBy.substring(_upstream.length)) : null;

  /// The package and version that a `transitive:` entry names. The last `@`
  /// parts them: `@scope/name@1.2.3`.
  (String, String)? get blocker {
    if (!transitive) return null;
    final rest = blockedBy.substring(_transitive.length);
    final at = rest.lastIndexOf('@');
    if (at < 0) return ('', pythonStrip(rest));
    return (
      pythonStrip(rest.substring(0, at)),
      pythonStrip(rest.substring(at + 1)),
    );
  }
}

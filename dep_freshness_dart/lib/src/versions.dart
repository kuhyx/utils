import 'package:dep_freshness/src/pep440.dart';
import 'package:python_compat/python_compat.dart';

final RegExp _semver = RegExp(
  r'^v?(\d+(?:\.\d+){0,2})(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?$',
);
// A tag that carries its project name: `natural-comparator-1.1`. Google's
// `v3-rev197-1.25.0` is not one, as `v3-` is a generation of the API.
final RegExp _tagPrefix = RegExp(r'^[A-Za-z][A-Za-z_.-]*?-(?=v?\d)');
final RegExp _google = RegExp(r'^(v\d+)-rev(\d+)-(\d+(?:\.\d+)*)$');
final RegExp _exact = RegExp(
  r'^\s*(?:==\s*)?(?:[A-Za-z][A-Za-z_.-]*?-(?=v?\d))?'
  r'v?\d+(?:\.\d+)*(?:(?:a|b|rc)\d+)?(?:\.post\d+)?(?:\.dev\d+)?'
  r'(?:[-+][0-9A-Za-z.-]+)?\s*$',
);
final RegExp _leadingV = RegExp('^v+');

/// The generation of a Google API client, and its rank in that generation.
typedef GoogleKey = ({String generation, Version library, BigInt revision});

/// [raw] as the name of its project, mostly empty, and its version.
(String, String) splitTagPrefix(String raw) {
  final text = pythonStrip(raw);
  final end = _tagPrefix.firstMatch(text)?.end ?? 0;
  return (text.substring(0, end), text.substring(end));
}

/// A version to compare, or null. [strict] refuses to read only the core.
Version? parseVersion(String raw, {bool strict = false}) {
  final tail = splitTagPrefix(raw).$2;
  final version = Version.tryParse(tail.replaceFirst(_leadingV, ''));
  if (version != null || strict) return version;
  final core = _semver.firstMatch(tail)?[1];
  return core == null ? null : Version.tryParse(core);
}

/// Whether [raw] is a pre-release, by its text or by its parsed form.
bool isPrerelease(String raw) {
  final tail = splitTagPrefix(raw).$2;
  if (tail.split('+').first.replaceFirst(_leadingV, '').contains('-')) {
    return true;
  }
  return parseVersion(raw)?.isPrerelease ?? false;
}

String _canonical(String raw) {
  if (_google.hasMatch(pythonStrip(raw))) return pythonStrip(raw);
  final (prefix, tail) = splitTagPrefix(raw);
  return prefix + tail.replaceFirst(_leadingV, '');
}

String? _newest(Iterable<String?> candidates, {required bool prereleases}) {
  (Version, String)? best;
  for (final raw in candidates) {
    if (raw == null || raw.isEmpty) continue;
    if (!prereleases && isPrerelease(raw)) continue;
    final version = parseVersion(raw, strict: prereleases);
    if (version == null) continue;
    if (best == null || version.compareTo(best.$1) > 0) {
      best = (version, _canonical(raw));
    }
  }
  return best?.$2;
}

/// The highest of [candidates] that is no pre-release.
String? newestStable(Iterable<String?> candidates) =>
    _newest(candidates, prereleases: false);

/// The newest stable, or the newest pre-release when none was ever stable.
String? reference(Iterable<String?> candidates) =>
    newestStable(candidates) ?? _newest(candidates, prereleases: true);

/// The parts of a Google API client version such as `v3-rev20260901-2.0.0`.
GoogleKey? googleApiKey(String raw) {
  final match = _google.firstMatch(pythonStrip(raw));
  if (match == null) return null;
  return (
    generation: match[1]!,
    library: Version.tryParse(match[3]!)!,
    revision: BigInt.parse(match[2]!),
  );
}

/// Compares two clients of one generation.
int compareGoogle(GoogleKey a, GoogleKey b) {
  final library = a.library.compareTo(b.library);
  return library != 0 ? library : a.revision.compareTo(b.revision);
}

/// The newest Google API client of each generation, with spaces between.
String? newestPerGeneration(Iterable<String?> candidates) {
  final best = <String, (GoogleKey, String)>{};
  for (final raw in candidates) {
    final key = googleApiKey(raw ?? '');
    if (key == null) continue;
    final known = best[key.generation];
    if (known == null || compareGoogle(key, known.$1) > 0) {
      best[key.generation] = (key, pythonStrip(raw!));
    }
  }
  if (best.isEmpty) return null;
  return (best.keys.toList()..sort()).map((g) => best[g]!.$2).join(' ');
}

/// Whether [pinned] is older than [latest]; false when one cannot be read.
bool behind(String pinned, String latest) {
  final (left, right) = (parseVersion(pinned), parseVersion(latest));
  return left != null && right != null && left.compareTo(right) < 0;
}

/// The version that an exact [constraint] names, or null for a range.
String? exactPin(String constraint) {
  final text = pythonStrip(constraint);
  if (!_exact.hasMatch(text)) return null;
  return _canonical(pythonStrip(text.replaceFirst(RegExp('^=+'), '')));
}

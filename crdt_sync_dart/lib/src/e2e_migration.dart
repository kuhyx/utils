/// The one-time copy from a plaintext prefix to `<prefix>-e2e`.
///
/// Re-encrypting in place is rejected: an old build still writing the old
/// prefix would be broken mid-migration. Instead the old prefix stays
/// untouched until [deletePlaintextPrefix] verifies the copy.
library;

import 'dart:convert';

import 'e2e_blobs.dart';
import 'e2e_key.dart';
import 'encrypting_store.dart';
import 'log.dart';
import 'record.dart';
import 'remote_store.dart';
import 'store.dart';

/// Where an app's encrypted data lives, derived from its old plaintext prefix.
class E2eLayout {
  const E2eLayout._(this.prefix, this.revsPath, this.e2ePath);

  /// `<oldPrefix>-e2e`, with revisions and header apart from the old ones so
  /// old builds neither see nor clobber them.
  ///
  /// A slashless prefix (`settings-sync`) keeps revisions and header inside
  /// its own node, as `defaultRevsPath` does, never at the database root.
  factory E2eLayout.of(String oldPrefix) {
    final prefix = '$oldPrefix-e2e';
    final cut = oldPrefix.lastIndexOf('/');
    if (cut < 0) {
      return E2eLayout._(prefix, '$prefix/revs', '$prefix/e2e');
    }
    final parent = oldPrefix.substring(0, cut);
    return E2eLayout._(prefix, '$parent/revs-e2e', defaultE2ePath(prefix));
  }

  final String prefix;
  final String revsPath;
  final String e2ePath;
}

class MigrationReport {
  const MigrationReport(this.copied, this.skipped);

  /// Blobs written (new or changed) this run.
  final int copied;

  /// Source blobs unreadable as a log, relative path.
  final List<String> skipped;
}

EncryptingStore _dest(RemoteStore store, E2eKey key, E2eLayout layout) =>
    EncryptingStore(
      store,
      key,
      pathPrefix: layout.prefix,
      revsPath: layout.revsPath,
      e2ePath: layout.e2ePath,
    );

/// Order-independent signature of a log, to tell "same records" cheaply.
String _signature(Log log) {
  final ids = log.keys.toList()..sort();
  return jsonEncode([
    for (final id in ids)
      [
        id,
        log[id]!.deleted,
        log[id]!.deletedHlc?.toStr(),
        [
          for (final name in (log[id]!.fields.keys.toList()..sort()))
            [
              name,
              jsonEncode(log[id]!.fields[name]!.$1),
              log[id]!.fields[name]!.$2.toStr(),
            ],
        ],
      ],
  ]);
}

Log? _parse(String text) {
  try {
    return logFromJson(text);
  } on FormatException {
    return null;
  } on TypeError {
    return null;
  }
}

/// Copies every readable plaintext log under [fromPrefix] into the encrypted
/// prefix, merging into what is already there. Idempotent: an unchanged
/// destination is not rewritten. Never touches [fromPrefix].
Future<MigrationReport> copyToEncrypted({
  required RemoteStore store,
  required E2eKey key,
  required String fromPrefix,
  required E2eLayout layout,
}) async {
  final dest = _dest(store, key, layout);
  var copied = 0;
  final skipped = <String>[];
  final blobs = await listBlobs(store, fromPrefix);
  for (final MapEntry(key: rel, value: text) in blobs.entries) {
    final source = _parse(text);
    if (source == null) {
      skipped.add(rel);
      continue;
    }
    if (source.isEmpty) continue;
    final path = '${layout.prefix}/$rel';
    final existing = await dest.getFileText(path);
    final current = existing == null ? null : _parse(existing);
    // Not a sync log (an app's own blob): never overwrite it.
    if (existing != null && current == null) continue;
    final merged = mergeLogs(current ?? <String, Record>{}, source);
    if (current != null && _signature(merged) == _signature(current)) continue;
    await dest.putFileText(path, logToJson(merged), message: 'e2e copy');
    copied++;
  }
  return MigrationReport(copied, skipped);
}

/// The blobs of [source] (path relative to the old prefix -> text) that the
/// encrypted copy does not fully hold, or that are no log. An empty log has
/// nothing to lose, so it never counts.
Future<List<String>> _missing(
  Map<String, String> source,
  EncryptingStore dest,
  E2eLayout layout,
) async {
  final missing = <String>[];
  for (final rel in source.keys.toList()..sort()) {
    final old = _parse(source[rel]!);
    if (old != null && old.isEmpty) continue;
    if (old == null || !await _holds(dest, '${layout.prefix}/$rel', old)) {
      missing.add(rel);
    }
  }
  return missing;
}

Future<bool> _holds(EncryptingStore dest, String path, Log old) async {
  final String? text;
  try {
    text = await dest.getFileText(path);
  } on FormatException {
    return false;
  }
  final current = text == null ? null : _parse(text);
  return current != null &&
      _signature(mergeLogs(current, old)) == _signature(current);
}

/// The old blobs, by path relative to [fromPrefix], that the encrypted copy
/// does not fully hold. Throws when the old prefix cannot be read in full.
Future<List<String>> unverifiedBlobs({
  required RemoteStore store,
  required E2eKey key,
  required String fromPrefix,
  required E2eLayout layout,
}) async => _missing(
  await listBlobs(store, fromPrefix, strict: true),
  _dest(store, key, layout),
  layout,
);

/// True when every plaintext blob is contained in the encrypted copy and none
/// is unreadable.
Future<bool> verifyCopy({
  required RemoteStore store,
  required E2eKey key,
  required String fromPrefix,
  required E2eLayout layout,
}) async => (await unverifiedBlobs(
  store: store,
  key: key,
  fromPrefix: fromPrefix,
  layout: layout,
)).isEmpty;

/// Deletes the plaintext prefix, only when the copy holds all of it. Returns
/// whether it deleted.
///
/// Deletes exactly the blobs it verified: one that an old build adds in the
/// meantime stays.
Future<bool> deletePlaintextPrefix({
  required RemoteStore store,
  required E2eKey key,
  required String fromPrefix,
  required E2eLayout layout,
}) async {
  final blobs = await listBlobs(store, fromPrefix, strict: true);
  final missing = await _missing(blobs, _dest(store, key, layout), layout);
  if (missing.isNotEmpty) return false;
  for (final rel in blobs.keys) {
    await store.deleteFile('$fromPrefix/$rel', message: 'e2e cleanup');
  }
  return true;
}

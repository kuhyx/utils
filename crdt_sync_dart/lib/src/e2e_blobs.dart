/// Reads every text blob under an old (plaintext) prefix, for the e2e copy.
library;

import 'e2e_key.dart';
import 'remote_store.dart';
import 'sync.dart';

/// Every text blob under [root], keyed by path relative to it: flat
/// `<node>.json` leaves and nested `<device>/<file>` blobs. Real RTDB bulk
/// reads return direct string children only, so dirs are walked.
///
/// A blob that cannot be read is left out, so the copy takes what it can and
/// gets the rest next time. With [strict] the error is thrown instead: a
/// cleanup must never delete a blob it did not see.
Future<Map<String, String>> listBlobs(
  RemoteStore store,
  String root, {
  bool strict = false,
}) async {
  Future<T> guard<T>(Future<T> Function() read, T fallback) async {
    try {
      return await read();
    } on Object {
      if (strict) rethrow;
      return fallback;
    }
  }

  final skip = {
    defaultRevsPath(root),
    defaultE2ePath(root),
    '$root/revs',
    '$root/e2e',
  };
  final out = <String, String>{};
  if (store is BulkMapReader) {
    out.addAll(await (store as BulkMapReader).getStringMap(root));
  }
  for (final name in await store.listDirectory(root)) {
    final full = '$root/$name';
    if (out.containsKey(name) || skip.contains(full)) continue;
    final children = await guard(() => store.listDirectory(full), <String>[]);
    if (children.isEmpty) {
      final text = await guard(() => store.getFileText(full), null);
      if (text != null) out[name] = text;
      continue;
    }
    for (final child in children) {
      final text = await guard(() => store.getFileText('$full/$child'), null);
      if (text != null) out['$name/$child'] = text;
    }
  }
  out.removeWhere((rel, _) => skip.contains('$root/$rel'));
  return out;
}

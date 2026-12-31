import 'dart:io';

/// Writes [text] to [file] atomically, readable only by this user.
///
/// `createTemp` makes a folder that only this user can enter, so the text is
/// never readable by others, not even before the `chmod`. Each write has its
/// own folder: two processes that share the file cannot mix their halves.
Future<void> writePrivateFile(File file, String text) async {
  await file.parent.create(recursive: true);
  final name = file.uri.pathSegments.last;
  final folder = await file.parent.createTemp('.$name.');
  try {
    final temp = File('${folder.path}/$name');
    await temp.create();
    if (!Platform.isWindows) {
      final result = await Process.run('chmod', ['600', temp.path]);
      if (result.exitCode != 0) {
        throw FileSystemException('chmod 600 failed: ${result.stderr}', name);
      }
    }
    await temp.writeAsString(text, flush: true);
    await temp.rename(file.path);
  } finally {
    await folder.delete(recursive: true);
  }
}

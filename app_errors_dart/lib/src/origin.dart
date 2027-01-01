import 'dart:io';

/// The owner guessed for an app whose report names no repo and that has no
/// checkout.
const String owner = 'kuhyx';

/// Long enough for a local `git`; one that hangs must not stop the ingest.
const String _gitSeconds = '5';

final RegExp _github = RegExp(
  r'^(?:https?://(?:[^@/]+@)?github\.com/|ssh://git@github\.com(?::\d+)?/'
  r'|git@github\.com:)([^/\s]+/[^/\s]+?)(?:\.git)?/?$',
);

/// `owner/name` of a GitHub remote; null for any other address.
String? slugFromUrl(String url) => _github.firstMatch(url.trim())?[1];

/// `owner/name` of the origin of [checkout]; null if it is no checkout, or if
/// its origin is not on GitHub.
String? originSlug(Directory checkout) {
  // Without this look git walks up to a repo that holds the folder.
  if (FileSystemEntity.typeSync('${checkout.path}/.git') ==
      FileSystemEntityType.notFound) {
    return null;
  }
  try {
    final git = Process.runSync('timeout', [
      _gitSeconds,
      'git',
      '-C',
      checkout.path,
      'remote',
      'get-url',
      'origin',
    ]);
    return git.exitCode == 0 ? slugFromUrl(git.stdout as String) : null;
  } on ProcessException {
    return null;
  }
}

/// The repo of the app in [folder] of [sources], else a guess by its name.
String repoSlug(Directory sources, String folder) =>
    originSlug(Directory('${sources.path}/$folder')) ?? '$owner/$folder';

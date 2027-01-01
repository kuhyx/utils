import 'package:devstats/src/git.dart';

/// The lines of one file in one commit; a binary has none.
typedef FileChange = ({String path, int added, int removed, bool binary});

/// One commit that is not a merge.
class Commit {
  /// Creates it.
  const Commit({
    required this.sha,
    required this.time,
    required this.email,
    required this.files,
    this.authorTime = 0,
    this.subject = '',
  });

  /// Its hash.
  final String sha;

  /// When it was committed, in seconds.
  final int time;

  /// The address of the author, in lower case.
  final String email;

  /// What it changed.
  final List<FileChange> files;

  /// When it was written, in seconds.
  final int authorTime;

  /// The first line of its message.
  final String subject;

  /// Equal for a commit and its rewritten copy in another repo.
  (String, int, String) get identity => (email, authorTime, subject);

  /// How many lines it changed.
  int get churn =>
      files.fold(0, (sum, file) => sum + file.added + file.removed);
}

const String _format = '%x1e%H%x1f%ct%x1f%ae%x1f%at%x1f%s';

/// Where a commit begins: a subject or a file name may hold the sign as well.
final RegExp _start = RegExp('\x1e(?=[0-9a-f]{40,64}\x1f-?[0-9]*\x1f)');

/// Reads `git log --numstat -z`: a header that ends with NUL, then for each
/// file `added TAB removed TAB path NUL`; a rename has an empty path, and the
/// old and the new one after it.
List<Commit> parseLog(String text) => [
  for (final record in text.split(_start).skip(1)) _commit(record),
];

Commit _commit(String record) {
  final end = record.indexOf('\x00');
  final [sha, time, email, authorTime, ...subject] =
      (end < 0 ? record : record.substring(0, end)).split('\x1f');
  return Commit(
    sha: sha,
    time: int.tryParse(time) ?? 0,
    email: email.toLowerCase(),
    files: end < 0 ? const [] : _files(record.substring(end + 1).split('\x00')),
    authorTime: int.tryParse(authorTime) ?? 0,
    subject: subject.join('\x1f'),
  );
}

final RegExp _lineEnds = RegExp(r'^\n+');

List<FileChange> _files(List<String> words) {
  final files = <FileChange>[];
  for (var at = 0; at < words.length; at++) {
    final word = words[at].replaceFirst(_lineEnds, '');
    if (word.isEmpty) continue;
    final [added, removed, ...rest] = word.split('\t');
    var path = rest.join('\t');
    if (path.isEmpty) path = words[at += 2];
    files.add((
      path: path,
      added: int.tryParse(added) ?? 0,
      removed: int.tryParse(removed) ?? 0,
      binary: added == '-',
    ));
  }
  return files;
}

/// The commits that [refs] reach, without merges, from the second [since] on.
Future<List<Commit>> readCommits(
  String repo,
  List<String> refs,
  int since,
) async {
  final from = DateTime.fromMillisecondsSinceEpoch(
    since * 1000,
    isUtc: true,
  ).toIso8601String().replaceFirst('.000Z', '+00:00');
  final log = await git(repo, [
    ...['log', ...refs, '--no-merges', '--since=$from', '--numstat', '-z'],
    ...['--format=$_format', '--'],
  ]);
  return [
    for (final commit in parseLog(log))
      if (commit.time >= since) commit,
  ];
}

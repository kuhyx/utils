import 'package:devstats/src/git.dart';

/// A branch or a tag: its hash, the branch it stands for, when it was made.
typedef Ref = ({String sha, String symbolic, int created});

/// A tag, by the hash of its object, and when it was made.
typedef Tag = ({String sha, int time});

const String _origin = 'refs/remotes/origin/';
const String _heads = 'refs/heads/';

/// Every local branch, every branch of origin and every tag, by its name.
Future<Map<String, Ref>> listRefs(String repo) async {
  final text = await git(repo, [
    'for-each-ref',
    '--format=%(refname)%09%(symref)%09%(objectname)%09%(creatordate:unix)',
    ...[_heads, _origin, 'refs/tags/'],
  ]);
  return {
    for (final line in text.split('\n'))
      if (line.split('\t') case [
        final name,
        final symbolic,
        final sha,
        final created,
      ])
        name: (
          sha: sha,
          symbolic: symbolic,
          created: int.tryParse(created) ?? 0,
        ),
  };
}

/// Every tag: the day of the tagger, or of the commit for a plain one.
List<Tag> tagsOf(Map<String, Ref> refs) => [
  for (final MapEntry(key: name, value: ref) in refs.entries)
    if (name.startsWith('refs/tags/')) (sha: ref.sha, time: ref.created),
];

/// The refs to log for the default branch: the local one, and that of origin
/// if it stands elsewhere. Nothing is fetched or pulled: work that was pushed
/// from a worktree is only on the second one. Empty if there is no local one.
List<String> defaultRefs(Map<String, Ref> refs) {
  final head = refs['${_origin}HEAD']?.symbolic ?? '';
  final names = [
    if (head.isNotEmpty) head.replaceFirst(RegExp('^$_origin'), ''),
    ...['main', 'master'],
  ];
  for (final name in names) {
    final (local, remote) = (refs['$_heads$name'], refs['$_origin$name']);
    if (local == null) continue;
    return [
      '$_heads$name',
      if (remote != null && remote.sha != local.sha) '$_origin$name',
    ];
  }
  return const [];
}

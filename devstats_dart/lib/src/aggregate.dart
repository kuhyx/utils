import 'package:devstats/src/excludes.dart';
import 'package:devstats/src/numstat.dart';
import 'package:devstats/src/refs.dart';

/// Seconds in a day.
const int daySeconds = 86400;

/// The commits of one repo that count, and its tags.
typedef RepoData = ({String name, List<Commit> commits, List<Tag> tags});

/// What came in the last [days] days.
class Totals {
  /// Sums [repos] over the days before [now], in seconds.
  factory Totals.of(List<RepoData> repos, int days, double now) {
    final from = now - days * daySeconds;
    final (added, removed) = (<Bucket, int>{}, <Bucket, int>{});
    final active = <(int, int, int)>{};
    var (commits, tags, tagged) = (0, 0, 0);
    for (final repo in repos) {
      for (final commit in repo.commits) {
        if (commit.time < from) continue;
        commits++;
        final day = DateTime.fromMillisecondsSinceEpoch(commit.time * 1000);
        active.add((day.year, day.month, day.day));
        for (final file in commit.files) {
          if (file.binary) continue;
          final bucket = classify(file.path);
          added.update(
            bucket,
            (n) => n + file.added,
            ifAbsent: () => file.added,
          );
          removed.update(
            bucket,
            (n) => n + file.removed,
            ifAbsent: () => file.removed,
          );
        }
      }
      final here = repo.tags
          .where((tag) => from <= tag.time && tag.time <= now)
          .length;
      tags += here;
      if (here > 0) tagged++;
    }
    return Totals._(days, added, removed, commits, active.length, tags, tagged);
  }

  Totals._(
    this.days,
    this._added,
    this._removed,
    this.commits,
    this.activeDays,
    this.tags,
    this.reposWithTags,
  );

  /// How far back it goes.
  final int days;
  final Map<Bucket, int> _added;
  final Map<Bucket, int> _removed;

  /// How many commits.
  final int commits;

  /// On how many days there was one, by the clock of this PC.
  final int activeDays;

  /// How many tags.
  final int tags;

  /// In how many repos.
  final int reposWithTags;

  /// New lines in [bucket].
  int added(Bucket bucket) => _added[bucket] ?? 0;

  /// Lines that went from [bucket].
  int removed(Bucket bucket) => _removed[bucket] ?? 0;

  int _changed(Bucket bucket) => added(bucket) + removed(bucket);

  /// The headline: new lines of code less those that went.
  int get net => added(Bucket.code) - removed(Bucket.code);

  /// The same with docs and translations.
  int get netWithDocs => net + added(Bucket.docs) - removed(Bucket.docs);

  /// Which part of all changed lines the exclude list took out.
  double get excludedShare {
    final all = Bucket.values.map(_changed).reduce((a, b) => a + b);
    return all == 0 ? 0 : _changed(Bucket.excluded) / all;
  }
}

/// Counts each piece of work once across [repos].
///
/// A split or a fork has the same commits, rewritten or not. Copies share the
/// address, the time of the author and the subject; the one with more changed
/// lines stays, the first on a tie. A tag of an earlier repo goes too.
List<RepoData> withoutCopies(List<RepoData> repos) {
  final best = <(String, int, String), (int, Commit)>{};
  for (final (at, repo) in repos.indexed) {
    for (final commit in repo.commits) {
      final seen = best[commit.identity];
      if (seen == null || commit.churn > seen.$2.churn) {
        best[commit.identity] = (at, commit);
      }
    }
  }
  final kept = {for (final (at, commit) in best.values) (at, commit.sha)};
  final seenTags = <String>{};
  final result = <RepoData>[];
  for (final (at, repo) in repos.indexed) {
    result.add((
      name: repo.name,
      commits: [
        for (final commit in repo.commits)
          if (kept.contains((at, commit.sha))) commit,
      ],
      tags: [
        for (final tag in repo.tags)
          if (!seenTags.contains(tag.sha)) tag,
      ],
    ));
    seenTags.addAll(repo.tags.map((tag) => tag.sha));
  }
  return result;
}

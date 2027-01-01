/// The figures of https://veszelovszki.com/a/tpe/ (2026-10-24).
///
/// Cmdr's lines are for each calendar day, without generated code, libraries
/// and docs. What each figure stands for is in `../devstats/article.py`.
library;

/// The article.
const String articleUrl = 'https://veszelovszki.com/a/tpe/';

/// A span of days, with what Cmdr did in it.
enum Span {
  /// The last month.
  month(30, '30 d', locPerDay: 12000, commitsPerWorkday: 160),

  /// The last three months.
  quarter(90, '90 d', locPerDay: 9700),

  /// All of Cmdr.
  lifetime(300, '300 d ≈ lifetime', locPerDay: 4500, commitsPerWorkday: 55);

  const Span(
    this.days,
    this.label, {
    required this.locPerDay,
    this.commitsPerWorkday,
  });

  /// How long it is.
  final int days;

  /// Its name in a table.
  final String label;

  /// Cmdr's net lines of code for each calendar day.
  final int locPerDay;

  /// Cmdr's commits for each workday, where the article has the number.
  final int? commitsPerWorkday;

  /// Its name without the explanation.
  String get shortLabel => label.split(' ≈').first;
}

/// Lines of code for each day with a push, before any AI.
const int baselineLocPerWorkday = 194;

/// Cmdr's releases.
const int releasesPerWeek = 2;

/// "Discount it by 33%".
const double aiDiscount = 0.67;

/// The report cannot be read, is of no known format, or is broken.
class ReportError implements Exception {
  /// Creates the error.
  const ReportError(this.message);

  /// Which report, and why.
  final String message;
}

/// What the records of one path say together.
///
/// A report may name a file more than once. A line or a branch counts as
/// covered if any record covered it.
class FileRecord {
  final Map<int, bool> _lines = {};
  final Map<(int, int, int), bool> _branches = {};

  /// Adds what one record says of [line].
  void addLine(int line, {required bool covered}) =>
      _lines[line] = (_lines[line] ?? false) || covered;

  /// Adds what one record says of a branch: number [index] of [block].
  void addBranch(int line, int block, int index, {required bool covered}) {
    final key = (line, block, index);
    _branches[key] = (_branches[key] ?? false) || covered;
  }

  /// The gaps in the file [path].
  FileGap gapOf(String path) {
    final missed = [
      for (final MapEntry(:key, :value) in _branches.entries)
        if (!value) key.$1,
    ];
    return FileGap(
      path,
      totalLines: _lines.length,
      missedLines: [
        for (final MapEntry(:key, :value) in _lines.entries)
          if (!value) key,
      ]..sort(),
      totalBranches: _branches.length,
      missedBranchLines: missed.toSet().toList()..sort(),
      missedBranches: missed.length,
    );
  }
}

/// The coverage of one source file.
class FileGap {
  /// Creates it.
  const FileGap(
    this.path, {
    this.totalLines = 0,
    this.missedLines = const [],
    this.totalBranches = 0,
    this.missedBranchLines = const [],
    this.missedBranches = 0,
  });

  /// As the report names it.
  final String path;

  /// How many lines can run.
  final int totalLines;

  /// The lines that did not, in order.
  final List<int> missedLines;

  /// How many branches there are.
  final int totalBranches;

  /// The lines with a branch that was not taken, in order, each once.
  final List<int> missedBranchLines;

  /// How many branches were not taken.
  final int missedBranches;

  /// Lines and branches together: the worst file has the most.
  int get missed => missedLines.length + missedBranches;

  /// How much of the lines and branches ran; 100 for an empty file.
  double get percent {
    final total = totalLines + totalBranches;
    return total == 0 ? 100 : 100.0 * (total - missed) / total;
  }
}

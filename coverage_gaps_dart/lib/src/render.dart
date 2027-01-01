import 'package:coverage_gaps/src/gap.dart';
import 'package:python_compat/python_compat.dart';

/// Line numbers as `12-18, 40`.
String compactRanges(Iterable<int> lines) {
  final numbers = lines.toSet().toList()..sort();
  final parts = <String>[];
  for (var i = 0; i < numbers.length; i++) {
    final start = numbers[i];
    while (i + 1 < numbers.length && numbers[i + 1] == numbers[i] + 1) {
      i++;
    }
    parts.add(start == numbers[i] ? '$start' : '$start-${numbers[i]}');
  }
  return parts.join(', ');
}

/// The files with gaps whose path starts with [prefix], the worst first.
List<FileGap> selectGaps(
  Iterable<FileGap> gaps, {
  String prefix = '',
  int minMissed = 1,
}) =>
    [
      for (final gap in gaps)
        if (gap.path.startsWith(prefix) &&
            gap.missed >= (minMissed < 1 ? 1 : minMissed))
          gap,
    ]..sort((a, b) {
      final order = b.missed.compareTo(a.missed);
      return order != 0 ? order : compareByCodePoint(a.path, b.path);
    });

({int files, int lines, int branches}) _totalsOf(List<FileGap> files) => (
  files: files.length,
  lines: files.fold(0, (sum, gap) => sum + gap.missedLines.length),
  branches: files.fold(0, (sum, gap) => sum + gap.missedBranches),
);

/// The first [shown] of [files] for a program.
String toJson(String format, List<FileGap> files, int shown) {
  final total = _totalsOf(files);
  final listed = files.take(shown);
  return pythonJsonEncode({
    'format': format,
    'total': {
      'files': total.files,
      'missed_lines': total.lines,
      'missed_branches': total.branches,
    },
    'shown': listed.length,
    'files': [
      for (final gap in listed)
        {
          'path': gap.path,
          'percent_covered': double.parse(pythonFixed(gap.percent, 2)),
          'missed': gap.missed,
          'missed_lines': compactRanges(gap.missedLines),
          'missed_line_numbers': gap.missedLines,
          'missed_branch_count': gap.missedBranches,
          'missed_branch_lines': gap.missedBranchLines,
        },
    ],
  }, indent: 2);
}

/// The first [shown] of [files] as a list of tasks, to hand to an agent.
String toMarkdown(String format, List<FileGap> files, int shown) {
  final total = _totalsOf(files);
  final out = StringBuffer('# Coverage gaps\n\n')
    ..writeln(
      'Format: $format. Total: ${total.files} files with gaps, '
      '${total.lines} missed lines, ${total.branches} missed branches.',
    );
  if (shown < files.length) out.writeln('Showing the $shown worst files.');
  if (files.isEmpty) return '$out\nNo coverage gaps.\n';
  out.writeln(
    '\nWrite tests that cover every item below, then re-run the report.',
  );
  for (final (i, gap) in files.take(shown).indexed) {
    final percent = pythonFixed(gap.percent, 1);
    out.writeln('\n## ${i + 1}. `${gap.path}` - $percent% covered');
    if (gap.missedLines.isNotEmpty) {
      out.writeln(
        '- missed lines (${gap.missedLines.length}): '
        '${compactRanges(gap.missedLines)}',
      );
    }
    if (gap.missedBranches > 0) {
      out.writeln(
        '- missed branches (${gap.missedBranches}) at lines: '
        '${compactRanges(gap.missedBranchLines)}',
      );
    }
  }
  return '$out';
}

/// A coverage report in, a list of what no test reached out.
///
/// Reads lcov, Cobertura XML, JaCoCo XML and the JSON of coverage.py. The exit
/// code is the verdict, so a hook needs no model to read it.
library;

export 'src/cli.dart' show runCoverageGaps;
export 'src/gap.dart' show FileGap, FileRecord, ReportError;
export 'src/render.dart' show compactRanges, selectGaps, toJson, toMarkdown;
export 'src/report.dart' show formatOf, gapsOf, loadReport;

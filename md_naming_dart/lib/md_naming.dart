/// Fails when a markdown file is not README, CLAUDE* or DOCS*.
library;

export 'src/check.dart' show runMdNaming;
export 'src/rules.dart' show isExempt, isMarkdown, todoBanned, violationOf;

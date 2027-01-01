/// Time-boxed focus projects that stand in for chosen gates.
///
/// Start with `FocusProjects`: its extensions hold what it can do.
library;

export 'package:python_compat/python_compat.dart' show Day;

export 'src/checks.dart';
export 'src/edit.dart';
export 'src/errors.dart';
export 'src/evidence.dart';
export 'src/harvest.dart';
export 'src/interval.dart' show Interval;
export 'src/interview.dart';
export 'src/ledger.dart';
export 'src/milestones.dart';
export 'src/minutes.dart';
export 'src/open.dart';
export 'src/project.dart';
export 'src/projects.dart' show FocusProjects, PhoneCheck;
export 'src/sources/activity.dart'
    show ActivityLog, backingFrom, maxGapSeconds, maxSkewSeconds;
export 'src/status.dart';
export 'src/trip.dart' show Trip;
export 'src/wall_time.dart';

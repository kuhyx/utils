/// Days on which every gate app stands down: 35 a year, booked in advance.
///
/// A gate asks `FreeDays().isFreeDay()` and says nothing either way. What the
/// pool shares with the pool of sick days is in `day_pool.dart`.
library;

export 'package:python_compat/python_compat.dart' show Day;

export 'src/api.dart' show FreeDays, Status;
export 'src/budget.dart';
export 'src/cli.dart' show runCli;
export 'src/errors.dart';
export 'src/model.dart' show FreeDay;
export 'src/pool/pool.dart' show DayPool, PoolFile, UnreadablePoolException;
export 'src/pool/sync.dart' show PoolSync, SyncUnavailableException;
export 'src/workdays.dart';

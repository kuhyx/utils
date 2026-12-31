/// Sick days, on which every gate stands down but the lockers a day keeps.
///
/// A gate asks `SickDays().standsDown(Locker.diet)`.
library;

export 'package:freedays/day_pool.dart'
    show
        DayPool,
        PoolFile,
        PoolSync,
        SyncUnavailableException,
        UnreadablePoolException;
export 'package:python_compat/python_compat.dart' show Day;

export 'src/api.dart' show SickDay, SickDays, stateSick;
export 'src/cli.dart' show runCli;
export 'src/errors.dart';
export 'src/locker.dart' show Locker;

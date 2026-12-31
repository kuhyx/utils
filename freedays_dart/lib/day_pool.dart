/// A pool of marked days that a person's devices share.
///
/// The pool of free days and the pool of sick days differ in their rules. Their
/// files, their signed audit trail and their sync are the same, and live here.
library;

export 'src/pool/audit.dart' show PoolAudit;
export 'src/pool/command.dart'
    show PoolCommand, exitBadInput, exitOk, exitRefused, runPoolCommand;
export 'src/pool/pool.dart' show DayPool, PoolFile, UnreadablePoolException;
export 'src/pool/records.dart'
    show
        cleared,
        dayOf,
        daysWhere,
        hasState,
        latestClock,
        recordOf,
        resolveDay,
        textField;
export 'src/pool/sync.dart' show PoolSync, SyncUnavailableException;

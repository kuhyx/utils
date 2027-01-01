/// What each gate app earns or costs: gaming time and the shutdown hour.
///
/// A gate signs a fact in its ledger and has one `Earner` here. The apps that
/// enforce a day ask `EarnedTime.resolve`, so no two can disagree.
library;

export 'src/cli.dart' show integrityKeyPath, notClassified, runCli;
export 'src/core.dart' show EarnedTime, FocusLookup;
export 'src/credits.dart' show CreditReader;
export 'src/cs2_lock.dart' show LockDay, LockReader, lockDay, parseLockDay;
export 'src/evidence.dart' show EvidenceReader, realCredit;
export 'src/focus.dart'
    show FocusEarner, FocusProject, focusLedger, focusWatch, shareMinutes;
export 'src/ladder.dart';
export 'src/ledger.dart' show LedgerReader, dayWindow, windowUpTo;
export 'src/leisure.dart';
export 'src/match.dart'
    show CreditMatch, Log, Row, Window, cs2Minutes, focusMinutes, tutorMinutes;
export 'src/maturity.dart';
export 'src/policy.dart';
export 'src/progress.dart' show Progress, ProgressReader;
export 'src/quota.dart'
    show
        cs2PlayedFrom,
        cs2QuotaFor,
        cs2QuotaMinutes,
        tutorQuotaFor,
        tutorQuotaFrom,
        tutorQuotaMinutes;
export 'src/registry.dart' show Registry;
export 'src/resolve.dart';
export 'src/review.dart'
    show
        ReviewEarner,
        ReviewReader,
        acceptedLookbackDays,
        guardLedger,
        guardLedgerFor,
        review,
        reviewFrom,
        reviewLedger,
        reviewShutdownMinutes,
        reviewSource;
export 'src/year_pace.dart'
    show askOn, paceFrom, yearAsks, yearTargetHours, yearTargetMinutes;

# The tutor row contract (0.8.0)

Moved out of the README (0.24.0) to keep it under the line cap; unchanged.

**Mixed-day safe.** `credit_units` sums what
each counting row pays instead of counting rows (`_credits.row_units`, the
per-matcher reader `_match.ROW_UNITS`):

- `detail.minutes` (a positive JSON int, never a bool/float/string) is the
  active minutes the row pays. A row **without** it is a 0.7.0 15-minute
  block and pays 15 (`LEGACY_TUTOR_MINUTES`), so a day that mixes block rows
  and minute rows sums both, and an all-block day resolves exactly as 0.7.0
  did (min(15 n, 60) = 15 min(n, 4)). A row whose `minutes` is present but
  invalid is refused by `tutor_match` (logged) and pays nothing anywhere.
- An `entry_id` pays once; rows repeated under one id pay the **smallest**
  of their counts, so a replay or a rewrite can never raise a credit.
- What the writer ([kuhyx/tutor](https://github.com/kuhyx/tutor) `tutor/credit.py`) must guarantee: every
  new row carries `detail.minutes`; one row per credited minute,
  `entry_id = f"{session_id}-m{n}"` with `n` the session's n-th credited
  active minute (deterministic, so a retry rewrites the same id; never the
  `-b{n}` form); ids never cover overlapping minutes (no cumulative "total so
  far" rows); `detail.ended_at` is when the last paid minute ended (it picks
  the day, so a multi-minute row must never span local midnight); its own
  daily cap sums minutes (block rows as 15) up to 60. N-minute rows (e.g.
  every 5 minutes) are allowed under the same rules; each write fires
  screen-locker's `earner-bonus.path`, so per-minute rows rewrite the
  shutdown schedule once a minute.

Days before `TUTOR_FROM` resolve on `EARNERS` exactly as before. Consumers must
iterate `earners_for(day)`, never `EARNERS`; `resolve`/`base_for` default to
it, and ignore answers for an earner of another day's registry.

## The year pace sets the ask (0.32.0)

- From `PACE_FROM`, the day's ask sets the full pay.
- `PACE_FROM` is `2026-12-14`, the day kuhy set the pace.
- The year asks `15,000` minutes.
- Each dawn, `ceil(owed * weight / rest)` sets the ask.
- `owed` holds what the year still needs.
- `rest` sums the weights of the days left, this day too.
- Each day keeps its old weight: 15, 30 or 50.
- A day puts in at most its ask.
- The bank keeps the rest.
- When a day falls short, the next dawns spread the gap.
- No day asks more than 160 minutes.
- What a year still owes moves to the next year.
- A rule adds 90 minutes to each week.
- `EXTRA_FROM` sets the first day, `2027-01-03`.
- `EXTRA_TO` ends the rule on `2027-03-31`.
- The same weights split these minutes.
- The year still asks `250 h`.
- These minutes cut no ask before `2027-04-01`.
- From that day, each minute you did cuts the asks.
- The rule drops the minutes you did not do.
- `tutor_quota_on` gives the ask.
- `credit_units` takes that ask to scale the day.
- `_year_pace.py` holds the code.

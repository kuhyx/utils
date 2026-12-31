# gatelock (Dart)

Dart twin of the Python package `../gatelock`: the logic that needs no screen. The rules and their reasons stay in `../gatelock/README.md`. No lock app uses this package yet, and a lock app switches only in its own note.

- `LogIntegrity` signs and checks state files with the shared key. Without a key nothing is genuine, so a gate stays locked.
- `eveningLockdownToday` reads the stamp of night-lockdown. An unusable stamp means no lockdown.
- A signature that is not ASCII is not genuine. Python stops with an error there.

## Claims and turns

- `Arbiter` publishes a claim and keeps its file locked. `liveClaims` reads all of them, Python's too.
- The lock is `flock`, in `posix.dart`. `File.lock` of Dart takes another kind that Python does not see.
- `waitForTurn` waits with no window while a higher locker lives.
- `honoured` drops an agent release that breaks a rule. `bin/agent_release.dart` takes one.
- To try the release, start a fake lock in a temporary `GATELOCK_RUNTIME_DIR` first. A shell older than the lock is refused.
- A claim or morning file that is not UTF-8 is ignored. Python stops with an error there.

## The evening chain

- `EveningChain` tells which of book, tutor and LeetCode are unpaid tonight. `bin/evening_chain.dart` has `pending` and `run`, with the exit codes of Python.
- `pending` fails closed: what it cannot check is exit 2, and root then locks down.
- The live `evening-gates` service and the root check still call the Python one.
- `pending` only reads, so it is safe to run. `run` shows real gates: never run it to try it.

## Error reports

- `ErrorReporter` appends one JSON line per error or slow wait to the app-errors spool. It writes the same bytes as Python.
- It never throws: a report that fails is only logged.
- A wait that is not ended keeps the program open for up to 5 s.

`GrabPolicy` holds the presets of a soft and a hard lock.

A new rule goes into both twins in one commit; `test/twin_test.dart` fails if they differ.

## Commands

- test: `dart test`

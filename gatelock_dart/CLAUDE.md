# gatelock (Dart)

Dart twin of the Python package `../gatelock`: the logic that needs no screen. The rules and their reasons stay in `../gatelock/README.md`. No lock app uses this package yet, and a lock app switches only in its own note.

- `LogIntegrity` signs and checks state files with the shared key. Without a key nothing is genuine, so a gate stays locked.
- `eveningLockdownToday` reads the stamp of night-lockdown. An unusable stamp means no lockdown.
- A signature that is not ASCII is not genuine. Python stops with an error there.

A new rule goes into both twins in one commit; `test/twin_test.dart` fails if they differ.

## Commands

- test: `dart test`

# sql_drills (Dart)

Dart twin of `../sql_drills`: same drills, same rows, same words, same calls of docker, same files of made-up drills. Both use the same containers, root password and data folder, so they run side by side. A library only: `SqlDrills` is the way in.

The built-in drills are `../sql_drills/sql_drills/fixtures`. `lib/src/fixtures.g.dart` is a copy, so that a compiled program has them: after a change run `dart run tool/embed_fixtures.dart`. `dart run tool/regen_fixtures.dart` asks MySQL for the expected rows again, then embeds.

`lib/src/entities.g.dart` is the HTML5 table of `html.entities` in Python.

Differences from Python, on purpose:

- Bytes that are not UTF-8 show as U+FFFD; Python crashes.
- Digits of other scripts are not numbers, and an exponent over 999999 is compared as text (Python: `decimal.Overflow`).
- Names of tables fold by lower case, not by casefold.
- `expect_error` of a made-up drill must be a boolean.
- A broken drill folder is a `BrokenDrillError` with its name.
- A fetch without an answer in 60 s has words of its own.
- `Dialect` is an enum; `Dialect.of` throws the `DialectError`.
- A CSV cell over 128 KB works.

A new rule goes into both twins in one commit; the twin tests fail if they differ.

## Commands

- test: `dart test` (`test/twin_test.dart` gives random cells, statements and calls to both twins, with a fake docker; `SEED` and `ROUNDS` change them, `SHOW=1` prints how many were good ones). The PATH of a test user holds only the fake: with `/usr/bin` on it a broken fake lets the real docker start containers.
- live: `LIVE=1 dart test test/live_test.dart` starts the two real containers; `docker stop sql-drills-mysql sql-drills-postgres` afterwards.

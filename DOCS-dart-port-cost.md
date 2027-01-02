# This file shows the cost of the move to Dart

You find the rules in `DOCS-dart-port.md`.

## This table shows the cost of `diet-guard` on 2027-01-01

| What | Pilot: diet-guard | Before it: the utils libraries |
|---|---|---|
| Python lines replaced, without tests | 22300 | 59800 |
| Dart lines written | 12200, and 4700 of tests | 69400, and 37700 of tests |
| Hours of work | 2.7 | 28.4 |
| Sessions | 16 | see the transcripts of card `656f0d08` |
| Turns (answers of the model) | 440 | 5930 |
| Tool calls | 930 | 8010 |
| Tokens written by the model | 0.6 M | 5.3 M |
| Tokens put in the cache | 2.6 M | 20.6 M |
| Tokens read from the cache | 36 M | 911 M |

## This table shows the cost of `screen-locker` on 2027-01-01

| What | screen-locker |
|---|---|
| Python lines replaced, without tests | 25400, and 700 of TypeScript |
| Dart lines written | 13200, and 7900 of tests |
| Hours of work | 2.1 |
| Sessions | 25, up to two at the same time |
| Turns (answers of the model) | 620 |
| Tool calls | 1640 |
| Tokens written by the model | 0.8 M |
| Tokens put in the cache | 4.0 M |
| Tokens read from the cache | 52 M |

## This table shows the cost of `leetcode-guard` on 2027-01-01

| What | leetcode-guard |
|---|---|
| Python lines replaced | 1700 in tools and the tray, and 1700 of tests |
| Dart lines written | 2100, and 1900 of tests |
| Hours of work | 1.4 |
| Sessions | 4 |
| Turns (answers of the model) | 130 |
| Tool calls | 260 |
| Tokens written by the model | 0.2 M |
| Tokens put in the cache | 0.6 M |
| Tokens read from the cache | 10 M |

## This table shows the cost of `wake-alarm` on 2027-01-01

| What | wake-alarm |
|---|---|
| Python lines replaced | 6800, and 8800 of tests |
| Dart lines written | 4900, and 2200 of tests |
| Hours of work | 2.0 |
| Sessions | 8 |
| Turns (answers of the model) | 210 |
| Tokens written by the model | 0.3 M |
| Tokens put in the cache | 1.2 M |
| Tokens read from the cache | 20 M |

## This table shows the cost of `remont-guard` and `book-guard` on 2027-01-02

| What | Both guards, and the first part of `tutor` |
|---|---|
| Python lines replaced in `remont-guard` | 1800, and 900 of tests |
| Dart lines written in `remont-guard` | 2700, and 1100 of tests |
| Python lines replaced in `book-guard` | 16300, and 19700 of tests |
| Dart lines written in `book-guard` | 15100, and 3100 of tests |
| Dart lines written in `tutor` in the same hours | 20000, tests too |
| Hours of work | 2.8 |
| Sessions | 25 |
| Turns (answers of the model) | 720 |
| Tool calls | 1590 |
| Tokens written by the model | 1.0 M |
| Tokens put in the cache | 3.8 M |
| Tokens read from the cache | 59 M |

## This table shows the cost of `tutor` on 2027-01-02

| What | tutor, and the first part of `todoImplementer` |
|---|---|
| Python lines replaced in `tutor` | 50200, and 62600 of tests |
| Dart lines written in `tutor` | 50300, and 18700 of tests |
| Hours of work | 8.1, and a part of the 2.8 hours above |
| Sessions | 51 |
| Turns (answers of the model) | 1460 |
| Tool calls | 3200 |
| Tokens written by the model | 2.0 M |
| Tokens put in the cache | 8.1 M |
| Tokens read from the cache | 125 M |

## This table says how to read the cost

| Word | What it means |
|---|---|
| Hour of work | time with activity in the transcript; a pause counts for 10 minutes at most |
| Pilot | ran from 14:43 to about 17:30, with one restart of the PC |
| Lines that only moved | 4600 lines of Dart, from the app to the shared package; not in the table |
| Speed | the pilot was 4 times as fast per line as the libraries |
| Speed of `screen-locker` | 12400 lines per hour, as two sessions shared it: one took the lock window |
| Why it was fast | the libraries were ready, and the app had part of the logic in Dart |

## This table lists the bugs

| Code | Bug | State |
|---|---|---|
| old | the fixture builder for the catering read the live meal schedule | fixed |
| old | the same builder seeded meal slots in a raw form | fixed |
| old | the phone ranked foods by another measure than the PC | fixed |
| old | the phone read the catering panel as UTF-8 only when the reply said so | fixed |
| old | `prune-peers` leaves three files of a removed device, so it stays listed | open, the same in both versions |
| new | an error before the timer of the lock ran could lock him out | found in tests, fixed |
| new | `plan-week --day 2=1800` crashed | found on copies of the real data, fixed |
| new | one error message quoted its choices in another way | found by the comparison, fixed |
| new | `pc_side.sh status` said `dart` while Python still ran | found at the switch, fixed |

## This table lists the bugs of `screen-locker`

| Code | Bug | State |
|---|---|---|
| old | `--log-manual-workout` for today never adds time before the shutdown | open, the same in both versions |
| new | the table heads of the page broke in two lines on a phone | found by screenshots, fixed |
| new | the lock did not wait for the X server at login | found in the sandbox, fixed |
| new | two exceptions for `xml` in the freshness gate: the second one hides the first | fixed: one version in the whole repo |
| changed | no button has the keys at the start of the long wait | on purpose |

## This table lists the bugs of `leetcode-guard`

| Code | Bug | State |
|---|---|---|
| old | the gate took a full build queue for a red test | fixed: the script gives back 75 |

## This table lists the bugs of `wake-alarm`

| Code | Bug | State |
|---|---|---|
| new | `ring-wav` without its folder crashed | a test found it, fixed |
| changed | with no bar, a message replaces the box with the dots | on purpose |
| changed | a stopped ring ends with code 0, not 143 | on purpose: a stop is no error |
| tests | the first plan left out two tests of the phone code | now in Dart too |

## This table lists the bugs of `remont-guard` and `book-guard`

| Code | Bug | State |
|---|---|---|
| new | a program started while a lock file was open kept its lock | a test found it, fixed in `gatelock_dart` 0.1.5 |
| changed | with no screen, the lock of `remont-guard` waits for one | on purpose |

## This table lists the bugs of `tutor`

| Code | Bug | State |
|---|---|---|
| old | the server refused each task of the kind `sql_generate` | fixed |
| old | a SQL answer with wrong rows passed as right | fixed |
| tests | one test connected to the real relay for a moment | it wrote nothing; fixed |

## This table shows what we do not know yet

| Thing | State |
|---|---|
| The locks in Dart on the real screen | not seen yet; the cases hold on hidden screens |
| The Python code of diet-guard | stays as the way back; a note says when it can go |

## This table helps the next move

| Step | Why |
|---|---|
| Compare the files of Python and Dart, with the same home, clock and input | it found the bugs in the old code too |
| Run all commands on a copy of the real data before the switch | it found a crash that the tests missed |
| Test both locks on hidden screens with `gatelock_window/lib/nested.dart` | a bug can lock him out; try unlock, crash, stop and a broken log |
| Write a script for the way back, as `scripts/pc_side.sh` in diet-guard | one command goes back |
| Start each hidden lock with `packages/screen_locker_gate/tool/src/own_world.sh` | a test cannot change the real files of the PC |
| Run `deploy.sh` again when the build queue is full | the build comes first, so the old version still runs |
| Put the old fault back and run the new check | a check that stays green then proves nothing |
| List all scripts at the start | most served only the Python side, but two had to move |

## This table shows the work of the next moves

| Group | Lines | Hours of work | Tokens read from the cache |
|---|---|---|---|
| Lock apps: home-guard 3700, if he wants it back | 4000 | 0.4 to 2 | 0.01 to 0.1 billion |
| todoImplementer 72100, signal-bot 49300, foss-audit 26400, digital-wellbeing 14700 | 163000 | 16 to 77 | 0.3 to 2.5 billion |
| Rest of `~/src`: about 50 repos, cs2-coach 43500 and ksiegowosc 20000 the largest | 194000 | 19 to 92 | 0.3 to 2.9 billion |
| Go: unified-messenger 9000, diskmap 3900, foss-phone-suite 900, mail-client 400 | 14000 | 1 to 7 | 0.02 to 0.2 billion |
| Games to Godot: margin-call 8800, mahjong-teacher 6000, parody-factory-builder 1900 | 17000 | 2 to 8 | 0.03 to 0.3 billion |
| testsAndMisc, before pruning | 26000 | 3 to 12 | 0.04 to 0.4 billion |
| Sum | 418000 | 42 to 198 | 0.7 to 6.4 billion |

## This table says how to read the next moves

| Part | What it means |
|---|---|
| Lines | code in `~/src` on 2027-01-01, without tests |
| Not in the lines | shell, Dart, GDScript, Kotlin and code that stays |
| Low number | the speed of the two lock apps, 10000 lines per hour; for Python apps |
| High number | the speed of the libraries, 2100 lines per hour |
| Speed of `leetcode-guard` | 2400 lines per hour: its checks run a real browser |
| Speed of `wake-alarm` | 3400 lines per hour |
| Speed of `remont-guard` and `book-guard` | 6500 lines per hour, with the work on `tutor` in the same hours |
| Speed of `tutor` | about 5500 lines per hour, with the work on `todoImplementer` in the same hours |
| TypeScript and games | take the high number: nobody has measured their speed yet |
| mautrix bridges | not in the sum: the note for unified-messenger measures their size first |
| Shell | not in the sum: 140000 lines, and most of them stay |
| Tools in Godot games | not in the sum: 23000 lines of Python |
| Python with torch | stays, for example in portrait-forge |
| Real use of each lock app | adds days of waiting, but no work |

You add the cost of each app here.

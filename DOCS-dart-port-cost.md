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

## This table says how to read the cost

| Word | What it means |
|---|---|
| Hour of work | time with activity in the transcript; a pause counts for 10 minutes at most |
| Pilot | ran from 14:43 to about 17:30, with one restart of the PC |
| Lines that only moved | 4600 lines of Dart, from the app to the shared package; not in the table |
| Speed | the pilot was 4 times as fast per line as the libraries |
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

## This table shows what we do not know yet

| Thing | State |
|---|---|
| The lock in Dart on the real screen | not seen yet; 16 of 16 cases hold on hidden screens |
| The Python code of diet-guard | stays as the way back; a note says when it can go |

## This table helps the next move

| Step | Why |
|---|---|
| Compare the files of Python and Dart, with the same home, clock and input | it found the bugs in the old code too |
| Run all commands on a copy of the real data before the switch | it found a crash that the tests missed |
| Test both locks on hidden screens with `gatelock_window/lib/nested.dart` | a bug can lock him out; try unlock, crash, stop and a broken log |
| Write a script for the way back, as `scripts/pc_side.sh` in diet-guard | one command goes back |
| List all scripts at the start | most served only the Python side, but two had to move |

## This table shows the work of the next moves

| Group | Lines | Hours of work | Tokens read from the cache |
|---|---|---|---|
| Lock apps: screen-locker 26400, book-guard 19200, wake-alarm 8600, home-guard 3700, leetcode-guard 2100 | 60000 | 7 to 29 | 0.1 to 0.9 billion |
| todoImplementer 72100, tutor 62400, signal-bot 49300, foss-audit 26400, digital-wellbeing 14700 | 225000 | 27 to 107 | 0.4 to 3.4 billion |
| Rest of `~/src`: about 50 repos, cs2-coach 43500 and ksiegowosc 20000 the largest | 194000 | 23 to 92 | 0.3 to 2.9 billion |
| Go: unified-messenger 9000, diskmap 3900, foss-phone-suite 900, mail-client 400 | 14000 | 2 to 7 | 0.02 to 0.2 billion |
| Games to Godot: margin-call 8800, mahjong-teacher 6000, parody-factory-builder 1900 | 17000 | 2 to 8 | 0.03 to 0.3 billion |
| testsAndMisc, before pruning | 26000 | 3 to 12 | 0.04 to 0.4 billion |
| Sum | 536000 | 64 to 255 | 0.9 to 8.1 billion |

## This table says how to read the next moves

| Part | What it means |
|---|---|
| Lines | code in `~/src` on 2027-01-01, without tests |
| Not in the lines | shell, Dart, GDScript, Kotlin and code that stays |
| Low number | the speed of the pilot, 8300 lines per hour; likely for Python apps |
| High number | the speed of the libraries, 2100 lines per hour |
| TypeScript and games | take the high number: nobody has measured their speed yet |
| mautrix bridges | not in the sum: the note for unified-messenger measures their size first |
| Shell | not in the sum: 140000 lines, and most of them stay |
| Tools in Godot games | not in the sum: 23000 lines of Python |
| Python with torch | stays, for example in portrait-forge |
| Real use of each lock app | adds days of waiting, but no work |

You add the cost of each app here.

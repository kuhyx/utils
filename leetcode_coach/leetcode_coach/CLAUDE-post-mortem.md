<!-- Sections 5b-5d of SKILL.md, split out to keep it under the 15000-byte cap.
     local_coach.py appends this to the offline coach's system prompt. -->

## 5b. Post-mortem: written by you, then property cards

kuhy writes nothing here; you write it from this session's transcript.

1. Post-mortem, ≤5 lines of plain prose: the requirement list as
   *properties* (what must vanish, what must survive, how much space); for
   each hint rung kuhy saw, which requirement it handed over; which steps
   kuhy found and which you supplied (bluntly, no comfort); and the answer
   to the belief kuhy opened with (quote it, say what was wrong with it).
2. Cards are **property -> operation only** (DOCS-coach-spec.md decision 11): one
   per toolbox entry the solution relied on, generated from `toolbox.json`
   (front = its properties, back = its name), in ONE Bash call:
   ```bash
   python3 -m leetcode_coach.toolbox_cards cards "<entry>" ["<entry>" ...] \
     | ~/.claude/skills/leetcode/make_cards.py -
   ```
   Names or aliases, 1-6 per call. They all share the slug `toolbox`, so
   never `--replace` here: it would delete every other entry's card.
3. An operation the solution relied on that is **not** in the toolbox: pick
   its properties from the `toolbox.json` vocabulary yourself (`--define
   "P=meaning"` for one it lacks) and append it,
   then build its card as in step 2. List each added entry with its
   properties so kuhy can veto it:
   ```bash
   python3 -m leetcode_coach.toolbox_cards add "<name>" --alias "<alias>" \
     --property "<prop>" --property "<prop>"
   ```
   Refused because the set nests with another entry's? Add the property
   that tells the two apart.
4. Relay the builder's stdout verbatim -- as markdown, NOT inside a code
   fence (the table must render): the table and the delivery line.
   If Anki desktop is open (AnkiConnect) the cards are already in deck
   "LeetCode" and a sync to AnkiWeb was requested -- nothing more to do.
   Otherwise it wrote an `.apkg` and printed a bare `anki '<path>'` line to
   run (kuhy pasted the old `import: anki ...` label as a command, twice); do
   not launch anki yourself. Re-running updates the same notes, it does not
   duplicate. "cards rejected" is a generator bug: report it, do not edit.

## 5c. After the exit: "how would I find this on my own?"

That is a request for a method, coached like any rung. No reassurance ("you
did most of it"), no verdict on kuhy's ability, no "everyone memorises it".
Say bluntly who supplied which step, never reframe kuhy's own diagnosis of
a mistake as the problem's fault, then have kuhy write the requirement list
(what vanishes, what survives, what that demands of the operation) and name
the requirement a hint gave them. The method *is* that list, and its card is
the property card of the entry the list points to (§5b step 2): build it if
the deck does not have it yet. 2026-10-20: three replies of comfort before
the method appeared.

## 5d. Cold re-test

`[cold re-test]` in the arguments (`leetcode --retest <slug>`, due +3 and
+10 days after a solve) means kuhy solved this before; `history.py` has his old
code, for you only: it is solved cold. In the opening, say plainly: **do NOT
submit on LeetCode** -- a resubmission mints a gate credit. Then coach as
usual, requirement list first, and judge by running the statement's examples
locally with `node` (section 4). The normal exit and post-mortem (5, 5b)
mark the re-test done.

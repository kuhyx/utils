# This tool checks that docs use plain words

`plain-docs` reads a Markdown file and tests each line of text.
It knows English and Polish.
It splits the text into lines, list points, table cells, and code notes.
Only the length rule checks a cell with no stop at the end.
Each line must pass four rules.

## Each line must pass four rules

| `words` | In English, each word has one syllable and sits in the top `10k` list. |
| --- | --- |
| `words` | In Polish, each word has three syllables at most and sits in that list. |
| `length` | Each line has less than 15 words. |
| `passive` | No line puts the thing that gets the act first. |
| `svo` | Each line has a subject, a verb, and an object. |

The tool asks `spaCy` to map each line as a tree.
The tree shows the voice, the subject, the verb, and the object.
The tool turns each code span into one short name.
So code can't break a rule.
The tool finds the tongue of each line on its own.
So one file can mix English and Polish.

## The glossary lets a few long words in

Some long words have no short twin, like `server` or `session`.
The glossary lets them in.
In turn, each word keeps ONE sense in each doc.
`plain_docs/data/glossary_en.yaml` holds the list for English.
`plain_docs/data/glossary_pl.yaml` holds the list for Polish.
Each file has three parts.

- `terms` lists the long words and the one sense of each.
- `names` lists the names of tools and brands, like `Git` or `Flutter`.
- `avoid` lists the words to drop and the short word for each.

Each line in the glossary must pass the four rules too.
The tests check that.

## A repo can add its own words

A repo can keep a `.plain-docs.yaml` file at its root.
The file takes the same three parts as the glossary.
It can also set `lang: en` or `lang: pl` for the whole repo.
An `en:` or `pl:` part keeps its words to one tongue.
This repo has such a file, so you can read a real case.

```yaml
lang: en
terms:
  widget:
    means: A widget shows a small part of the app on the home screen.
names:
  Kotlin: Kotlin runs on Android phones.
```

## You set it up with one script

`install.sh` builds a `.venv` with both `spaCy` models.
It links the tool into `~/.local/bin`.

```sh
./install.sh
plain-docs README.md              # it lists each line that fails
plain-docs                        # it checks each doc in this folder
plain-docs --changed README.md    # it checks the lines you changed since HEAD
plain-docs --staged README.md     # it checks the lines that your commit adds
plain-docs --show-pass README.md  # it lists each line, pass or fail
plain-docs --lang pl README.md    # it reads each line as Polish
```

The tool gives back three codes.
`0` means that each line passed.
`1` means that at least one line failed.
`2` means bad flags.

## Dart code checks the docs

`plain_docs_dart` holds the rules, and a Python script asks `spaCy` for the trees.
The first run builds the tool, so it takes more time.
`UTILS_GATE=python` runs the old Python code.

## The tool skips docs for bots

You read a `README.md` or a `docs/` page.
A bot reads `CLAUDE.md`, `AGENTS.md`, a skill, or a prompt.
The tool skips the docs for bots and the code from other repos.
A repo can skip more files with an `exclude:` list in `.plain-docs.yaml`.

## These steps run the tests

```sh
cd ~/src/utils/plain_docs
.venv/bin/python -m pytest
.venv/bin/python scripts/check_glossary.py en pl
(cd ../plain_docs_dart && dart test)
```

## Two hooks keep the rules in force

The two hooks check new lines and skip old ones.
So an old doc can't block your work, but each new line must pass.

The Claude hook runs `hook_gate.py` on each file that Claude writes.
The gate lets code pass at once and starts `scripts/plain_docs_hook.sh` on a doc.
It checks the lines that changed since the last commit.
The check does not block Claude.
If a line fails, the hook wakes Claude and lists the bad lines.
Then Claude must fix them.
The hook skips files that git does not track.

The commit hook runs `scripts/check_plain_docs.sh` in this repo.
It checks the lines that each commit adds.
CI skips it, since the `spaCy` models live on your PC.
A repo turns it on with two files from `repo_contract/templates/`.

- The repo gets a copy of `check_plain_docs.shim.sh` as `scripts/check_plain_docs.sh`.
- `plain-docs-hook.yaml` holds the block for `.pre-commit-config.yaml`.

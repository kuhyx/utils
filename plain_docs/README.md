# This tool checks that docs use plain words

`plain-docs` reads a Markdown file and tests each line of text.
It knows English and Polish.
It splits the text into lines, list points, table cells, and code notes.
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
plain-docs README.md            # it lists each line that fails
plain-docs --all README.md      # it lists each line, pass or fail
plain-docs --lang pl README.md  # it reads each line as Polish
```

The tool gives back three codes.
`0` means that each line passed.
`1` means that at least one line failed.
`2` means bad flags.

## These steps run the tests

```sh
cd ~/src/utils/plain_docs
.venv/bin/python -m pytest
.venv/bin/python scripts/check_glossary.py en pl
```

## A hook can run it on each commit

You may add the hook, but you do not have to.
No repo runs it now.
This block in `.pre-commit-config.yaml` turns it on for a repo.

```yaml
  - repo: local
    hooks:
      - id: plain-docs
        name: plain docs
        entry: plain-docs
        language: system
        files: ^README\.md$
```

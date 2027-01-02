# owasp

This gate looks for the OWASP Top 10:2025 in all repos of `kuhyx`.
kuhy asked for it on 2027-01-02.
Three scanners do the work:

| Scanner | Finds | OWASP |
| --- | --- | --- |
| `gitleaks` | secrets | A04 |
| `opengrep` | unsafe code | A01, A02, A04 to A10 |
| `osv-scanner` | packages with a known hole | A03 |

## When it runs

| Moment | What it reads | What it does |
| --- | --- | --- |
| commit | the added lines | stops the commit |
| push | the commits that GitHub lacks | stops the push |
| push of a tag (a release) | all files since the last clean sweep | stops the push |
| each day at 05:30 | all files of all repos | makes tickets |

`gate_cap/gate_cap.sh` starts the gate next to each git hook.
The gate shares the 10 s of that hook.
`gate_cap/install.sh --all` runs each hour.
It gives both hooks to a new repo in `~/src`.
So a new repo waits one hour at most.
The daily sweep also reads the repos with no clone here.

The sweep writes `~/.local/state/app-errors/owasp.json`.
The board turns each entry into a ticket.
An agent then fixes the ticket, runs the tests and pushes.
A repo with no GitHub remote gets a desktop note.

## Commands

```bash
owasp/install.sh --timer         # the scanners and the daily sweep
owasp/owasp.sh staged            # the staged change
owasp/owasp.sh tree .            # all files of HEAD
owasp/owasp.sh status            # what the last sweep found
owasp/sweep.sh ~/src/<repo>      # sweep one repo now
owasp/tests/test_owasp.sh        # the tests
```

## A false alarm

Read the code first.
Then write the reason next to the exception:

- Code: put `nosemgrep: <rule> - <reason>` in a comment on that line.
- Secret: put `gitleaks:allow` on that line.
  For an old commit, put the id in `.gitleaksignore`.
- Package: add an `[[IgnoredVulns]]` entry to `osv-scanner.toml`.
  Put it next to the lock file.

## Rules

`rules.txt` lists the upstream rule files.
Their license forbids a copy in this repo.
So `install.sh` fetches them at a fixed commit.
`custom/` holds our own rules for Dart, GDScript, shell and config files.
Each own rule needs a bad line in `tests/bad`.
It needs a good line in `tests/good` too.
`owasp.sh selftest` checks both, and the sweep runs it each day.

## Limits

- The gate skips test code and vendored code.
- An old hole does not stop a commit.
  The daily sweep makes a ticket for it.
- The gate warns when `osv.dev` gives no answer.
  It then starts a full scan in the background.
- A package with no fixed version gets no ticket.
- No scanner sees a missing access check.
  A person or an agent must review the design (A01, A06).

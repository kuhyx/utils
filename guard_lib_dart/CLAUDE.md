# guard_lib (Dart)

`bin/guardctl.dart` is the Dart twin of `../guard-lib/guardctl` with its `lib/*.sh`, and of `verify-stage1.sh` (`guardctl-dart verify-stage1 <install.sh>`). It runs as root and holds kuhy's own locks: a bug locks him out or stops a guard.

- `cli.dart`: the commands. `file_guard.dart`: install, enforce. `unlock.dart`: unlock, uninstall, status, and what the pacman hooks call. `package_block.dart`: the block of a package. `locks.dart`: `chattr` and the mount. `conf.dart`: paths, log, conf files. `plugin.dart`: calls a plugin. `tools.dart`: words and programs. `verify.dart`: the live test.
- Conf files and plugins stay bash, and bash reads them. A plugin gets `common.sh`, so that file stays when the other shell files go.
- `../guard-lib/install.sh` compiles the program as the user of `sudo` and puts it at `/usr/local/lib/guard-lib/guardctl-dart`; the launcher `/usr/local/bin/guardctl` starts it when it is there. Not `scripts/dart_gate.sh`: root must not run a program from a cache that kuhy can write to.
- The way back: `sudo UTILS_GATE=python guard-lib/install.sh`, or delete `guardctl-dart`.

Never run `install.sh`, `guardctl` or `verify-stage1.sh` against the real system from here. The tests use fake tools (`test/fakes/tool.sh`), a made-up root (`unshare -r`), and an empty `/etc` (`test/fakes/sandbox.sh`).

Other than the shell, on purpose:

- Each plugin function runs in a bash of its own, so a variable does not last from one to the next. `exit 0` in `validate` means "valid"; the shell ended there and left the file open.
- What a conf file prints goes to stderr.
- An option without its value, and a command without a name, get words of their own (same code 1).
- `--days` is decimal (`010` is ten days) and has a limit of a million.
- A log that cannot be written is silent.
- Ctrl-C in the live test cleans up and ends it; the shell went on with the next step.

The same as the shell, though odd: an editor that fails, or deletes the file, ends `unlock` with the file open and the watcher stopped. A lock file that is not JSON ends `package-block check` with code 5, so pacman stops. An install whose target is missing leaves its conf file behind.

Change a rule? Change it in both, until the shell one is deleted.

## Commands

```bash
dart pub get
dart analyze
dart test                  # ROUNDS=900 SEED=3 dart test: more stories
```

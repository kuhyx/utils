# vmbox (Dart)

`bin/vm.dart` is the Dart twin of the host side of `../vmbox`: `bin/vm` with `lib/*.sh` and `lib/*.py`. `../vmbox/guest/` stays shell: it sets up a bare VM that has no Dart. The profiles stay there too; `VMBOX_DART_ROOT` says where that folder is.

- `cli.dart`: the commands. `box.dart`: settings, paths and notes of a sandbox. `overlay.dart`: new, reset, rm, list. `base.dart`: the base image. `launch.dart`: starts qemu. `firmware.dart`, `profile.dart`: what qemu gets.
- `run.dart`: `vm run`. `ssh.dart`, `serial.dart`: the two ways into the guest. `verdict.dart`: what happened to it.
- `wake.dart`, `alarm.dart`, `hibernate.dart`: `vm wake`. `desktop.dart`, `repo.dart`: lightdm, shims, folders of the host.
- `qmp.dart`: the socket of qemu, and the recorder of its events. The recorder is this same program, started with `--record`; it goes on after `vm` ends.
- `tools.dart`: words on the screen and programs of the host.

`../vmbox/bin/vm` starts the program that `scripts/dart_gate.sh --path` compiled. It never goes by exit code 125: a command in the guest may end with 125, and would run twice. The way back: `UTILS_GATE=python vm ...`. Both read the same sandboxes.

Other than the shell, on purpose:

- No `python3` and no `jq` on the host.
- `vm ssh` of a stopped sandbox does not print the number of the serial log (a stray `0`) first.
- `vm build` ends the build VM and deletes its folder also after a failure and after Ctrl-C.
- `vm wake`: an option without its value gets words; the shell ended without any. At the end of the wait the ssh of the command is ended too, not only its subshell. Errors of qemu start with `qmp:`.
- `vm repo` checks the name of the sandbox.
- Notes without `ssh_port` give one clear error. `vm list` sorts by plain order, not by locale. A timeout of qemu is one line, no traceback.
- SIGKILL goes only to a process that is still there.

The same as the shell, though odd: `vm run` on a guest that stays up gives 0 also when the command failed, because the code is that of `tee`. Only a command that itself calls `exit N` gives N.

Change a rule? Change it in both, until the shell one is deleted.

## Commands

```bash
dart pub get
dart analyze
dart test                  # cold about 40 s (was 51 s). ROUNDS=40 SEED=3 dart test: more random stories
ONLY="wake-up" dart test --plain-name "the stories"
```

`VMBOX_SETTLE_POWEROFF` is how long a run waits for a guest that goes down (30 s). Two stories set it to 6 s, as their guest never does.

The tests use a fake qemu, guest and ssh (`test/fakes/fake.dart`). On real VMs: `../vmbox/tests/destructive_demo.sh` and `../vmbox/tests/rtcwake_e2e.sh`, under `capped.sh`. Give them a `HOME` of their own with links to the base image, and another `VMBOX_SSH_PORT_BASE`.

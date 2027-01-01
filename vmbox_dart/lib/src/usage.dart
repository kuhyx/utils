/// What `vm --help` says.
library;

/// The commands.
const String usage = '''
Usage: vm <command> [args]

  build                       Build the golden base image (once, ~10 min)
  new <name> [--rtc <ts>] [--uefi] [--profile <p>]
                              Create a sandbox (instant; thin overlay)
  grow <name>                 Stretch the running guest's root to the whole
                              disk (a profile's disk is larger than the base)
  run <name> [--uefi|--bios] <command...>
                              Run a command in the sandbox, report the verdict
  start <name>                Boot the sandbox and wait until ssh answers
  wake <name> [--accel N] [--max-wait S] [--] <command...>
                              Run a command that arms the RTC and powers off or
                              hibernates; power the guest back on when its
                              CMOS alarm fires (see DOCS-rtc-wake.md)
  hibernate-setup <name> [--swap-mb N]
                              Swap + resume= so the guest can hibernate/resume
  ssh <name> [args...]        Interactive shell in the sandbox
  scp <name> <src> <dest>     Copy a host file into the sandbox
  share <host-path>           Expose a host dir to sandboxes (read-only bind)
  unshare <name>              Stop exposing it
  repo <name> <path> [--worktree]
                              Copy a host repo in (clone=HEAD, --worktree=uncommitted)
  screenshot <name> [out.png] Capture the guest screen (for locker tests)
  lightdm <name>              Switch the sandbox to lightdm autologin -> i3,
                              tty1 a plain getty (the host's login topology)
  shim <name> <tool> [mode]   Fake a hardware tool on PATH: exit[:N] | hang |
                              sleep:S; calls logged in /var/log/vmbox-shim/
  reset <name>                Wipe back to pristine (sub-second)
  rm <name>                   Delete the sandbox entirely
  list                        List sandboxes and their state

  --rtc <ts>  Pin the guest clock, e.g. 2026-08-22T20:55:00. Stored in the
              VM's meta and re-applied on EVERY launch: the shutdown scripts
              are gated on a 21:00-05:00 window, so an unpinned clock makes
              their tests nondeterministic.
  --uefi      Boot with OVMF instead of SeaBIOS. On `new` it is stored in meta
              (with a per-sandbox varstore); on `run` it is this launch only.
  --profile <p>  Give the sandbox the CPU, RAM, disk size, disk speed and CPU
              budget of one real machine (profiles/<p>.conf, e.g. yoga11e).
              Stored in meta and applied on every launch.

Examples:
  vm new demo --rtc 2026-08-22T20:55:00
  vm run demo 'sudo systemctl poweroff'      # -> verdict: clean poweroff
  vm reset demo                              # back to pristine
''';

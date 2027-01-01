/// What the two `vm` programs are asked to do.
library;

import 'dart:math';

import 'support.dart';

/// One call of `vm`, and a change of the world by hand before it.
typedef Step = ({
  List<String> args,
  Map<String, String> env,
  void Function(World)? change,
});

Step _vm(
  String line, {
  Map<String, String> env = const {},
  String? last,
  void Function(World)? change,
}) => (
  args: [...line.split(' ').where((word) => word.isNotEmpty), ?last],
  env: env,
  change: change,
);

Step _change(void Function(World) change) =>
    (args: const [], env: const {}, change: change);

Step _run(String command, [Map<String, String> env = const {}]) =>
    _vm('run a', last: command, env: env);

Map<String, String> _fail(String words) => {'FAKE_FAIL': words};

/// For a guest that goes down and never does: both would wait the whole 30 s.
const Map<String, String> _shortPoweroff = {'VMBOX_SETTLE_POWEROFF': '6'};

const Map<String, String> _serial = {'VMBOX_TRANSPORT': 'serial'};

/// The stories that always run.
final Map<String, List<Step>> stories = {
  'the life of sandboxes': [
    _vm('list'),
    _vm('new a'),
    _vm('new a'),
    _vm('new b --rtc 2026-08-22T20:55:00'),
    _vm('new c --uefi'),
    _vm('new d --profile yoga11e'),
    _vm('new e --profile zz'),
    _vm('new e --rtc'),
    _vm('new e --what'),
    _vm('new'),
    _vm('new a/b'),
    _vm('list'),
    _vm('rm b'),
    _vm('new f'),
    _vm('reset c'),
    _vm('reset d'),
    _vm('rm zz'),
    _vm('ls'),
    _vm('new g --uefi', env: {'VMBOX_OVMF_DESCRIPTOR': '/nope'}),
    _vm('new g --uefi', env: {'VMBOX_OVMF_CODE': '/nope'}),
    _vm('new g --uefi', env: {'VMBOX_OVMF_VARS': '/nope'}),
    _vm('new h', env: _fail('create')),
    _vm('new i', env: _fail('info')),
    _vm('list'),
  ],
  'a broken base image': [
    _vm('new a'),
    _change((world) => world.write('box/base/base.qcow2', 'other')),
    _vm('new b'),
    _vm('reset a'),
    _run('echo hi'),
    _change((world) => world.file('box/base/base.qcow2.sha256').deleteSync()),
    _vm('new b'),
    _change((world) => world.file('box/base/base.qcow2').deleteSync()),
    _vm('new b'),
    _vm('start a'),
  ],
  'runs that stay up': [
    _vm('new a'),
    _run('echo hi there'),
    _vm('run a --uefi', last: 'echo again'),
    _run('code 3'),
    _run('exit 4'),
    _run('exit 125'),
  ],
  'runs on the other firmware': [
    _vm('new a'),
    _vm('run a --bios'),
    _run('cut', _shortPoweroff),
    _vm('list'),
    _vm('start a'),
    _run('echo it', {'VMBOX_X_WAIT': '7'}),
    _vm('ssh a echo hi'),
    _vm('ssh a'),
    _vm('reset a'),
    _run('off 0'),
  ],
  'a clean end': [
    _vm('new a --rtc 2026-08-22T20:55:00'),
    _run('off 0'),
    _run('off 5'),
    _vm('list'),
    _run('later 6'),
    _vm('rm a'),
  ],
  'bad ends': [
    _vm('new a --uefi'),
    _run('off'),
    _run('dirty 2'),
    _run('reset 1'),
    _vm('reset a'),
    _run('echo back'),
  ],
  'a guest that dies': [
    _vm('new a --uefi'),
    _run('kill 3'),
    _run('panic 3', _shortPoweroff),
    _vm('run a', last: 'echo after a panic', env: _serial),
    _vm('rm a'),
  ],
  'a hibernation': [
    _vm('new a'),
    _run('hib'),
    _vm('list'),
    _run('hib 3'),
    _vm('run a --uefi', last: 'off 1'),
  ],
  'a guest that does not come back': [
    _vm('new a'),
    _run('brick 7 broken'),
    _run('echo hi', {'VMBOX_TRANSPORT': 'serial'}),
    _vm('reset a'),
  ],
  'a guest that does not come back at all': [
    _vm('new a'),
    _run('brick 7 dead'),
    _vm('start a', env: {'VMBOX_START_TIMEOUT': '2'}),
    _run('echo hi'),
    _run('echo hi', _serial),
  ],
  'the serial console': [
    _vm('new a'),
    _run('echo hi there', _serial),
    _run('code 3', _serial),
    _run('off 2', _serial),
    _vm('start a', env: {'VMBOX_START_TIMEOUT': '2', 'FAKE_BOOT': 'mute'}),
    _run('echo hi', _serial),
  ],
  'starts that fail': [
    _vm('new a'),
    _vm('start a', env: {'FAKE_BOOT': 'dead'}),
    _vm('start a', env: {'VMBOX_FIRMWARE': 'zz'}),
    _vm('start a', env: {'VMBOX_START_TIMEOUT': '2', 'FAKE_BOOT': 'mute'}),
    _vm('rm a'),
    _vm('new a'),
    _vm('start a', env: {'VMBOX_MEM': '512', 'VMBOX_SMP': '1'}),
    _vm('start a'),
  ],
  'a wake-up': [
    _vm('new a'),
    _vm('wake a', last: 'arm 2 1 1 off'),
    _vm('wake a --accel 2 --max-wait 9 -- arm 4 1 0 hib'),
    _vm('wake a', last: 'arm 1 1 1 dirty'),
    _vm('list'),
  ],
  'no wake-up': [
    _vm('new a --profile yoga11e'),
    _vm('wake a', last: 'arm 2 0 1 off'),
    _vm('wake a --max-wait 9', last: 'arm 99 1 1 off'),
    _vm('wake a', last: 'arm 2 1 1 reset'),
    _vm('wake a', last: 'arm 2 1 1 panic'),
    _vm('rm a'),
  ],
  'a bad wake-up': [
    _vm('new a --uefi'),
    _run('keep late'),
    _vm('wake a', last: 'arm 1 1 1 off'),
    _vm('wake a', last: 'echo up', env: {'VMBOX_WAKE_DOWN_TIMEOUT': '2'}),
    _vm('wake a', last: 'arm 1 1 1 kill'),
    _run('keep dead'),
    _vm('wake a', last: 'arm 1 1 1 off', env: {'VMBOX_WAKE_UP_TIMEOUT': '2'}),
  ],
  'words of wake': [
    _vm('new a'),
    _vm('wake a --accel 0 x'),
    _vm('wake a --max-wait x y'),
    _vm('wake a --accel 2'),
    _vm('wake a --max-wait 3 --'),
    _vm('wake a x', env: _fail('set-action')),
    _vm('wake a', last: 'arm 1 1 1 off', env: {'VMBOX_PM_BASE': '100'}),
  ],
  'a guest that learns to hibernate': [
    _vm('new a'),
    _vm('hibernate-setup a --swap-mb'),
    _vm('hibernate-setup a --swap-mb x'),
    _vm('hibernate-setup a', env: _fail('scp')),
    _vm('hibernate-setup a', env: _fail('sudo bash')),
    _vm('hibernate-setup a', env: _fail('CanHibernate')),
    _vm('hibernate-setup a --swap-mb 512'),
    _vm('hibernate-setup a'),
  ],
  'lightdm': [
    _vm('new a'),
    _vm('lightdm a', env: _fail('scp')),
    _vm('lightdm a', env: _fail('chmod')),
    _vm('lightdm a', env: _fail('is-active')),
    _vm('lightdm a'),
    _vm('lightdm'),
  ],
  'tools in the guest': [
    _vm('new a'),
    _vm('grow a'),
    _vm('scp a /etc/hostname /tmp/x'),
    _vm('screenshot a'),
    _vm('repo a /etc'),
    _vm('shim a rtcwake'),
    _vm('shim a rtcwake sleep:3'),
    _vm('shim a rtcwake hang', env: _fail('chmod')),
    _vm('shim a rtcwake hang', env: _fail('scp')),
    _vm('shim a'),
    _vm('grow a'),
    _vm('grow a', env: _fail('growpart')),
    _vm('scp a /etc/hostname /tmp/x'),
    _vm('scp a /etc/hostname /tmp/x', env: _fail('scp')),
    _vm('scp a /nope /tmp/x'),
    _vm('scp a /etc/hostname'),
    _vm('screenshot a'),
    _vm('screenshot a shot.png'),
    _vm('screenshot a', last: '@/a shot.png'),
    _vm('screenshot a', env: _fail('screendump')),
    _vm('screenshot a /nope/x.png'),
  ],
  'folders of the host': [
    _vm('new a'),
    _vm('start a'),
    _vm('share @/pkg'),
    _vm('share @/pkg'),
    _vm('unshare pkg'),
    _vm('unshare pkg'),
    _vm('share @/pkg/', env: _fail('--bind')),
    _vm('share @/pkg/', env: _fail('remount')),
    _vm('unshare pkg', env: _fail('umount')),
    _vm('repo a @/pkg'),
    _vm('repo a @/pkg --worktree'),
    _vm('repo a @/pkg/ --worktree', env: _fail('rsync')),
    _vm('repo a /nope'),
    _change((world) => world.write('repo/.git/HEAD', 'ref: refs/heads/main\n')),
    _vm('repo a @/repo'),
    _vm('repo a @/repo --worktree'),
    _vm('repo a @/repo', env: _fail('clone')),
    _vm('repo a @/repo', env: _fail('rev-parse')),
  ],
  'the base image': [
    _vm('build'),
    _vm('build --force'),
    _vm('new a'),
    _change((world) {
      world.file('box/base/id_ed25519').deleteSync();
      world.file('box/base/cloudimg.qcow2').deleteSync();
    }),
    _vm('build --force', env: _fail('checksum')),
    _vm('build --force', env: {'VMBOX_HOST_PKG_CACHE': '/nope'}),
    _vm('list'),
  ],
  // The shell leaves the machine of a failed build running, so each of these
  // ends its story.
  for (final words in ['provision.sh', 'test -e', 'scp'])
    'a build without $words': [_vm('build --force', env: _fail(words))],
  'a wrong call': [
    for (final line in [
      ...['', 'help', 'what', 'run', 'run zz x', 'start', 'start zz', 'wake'],
      ...['wake zz x', 'scp', 'scp a b c', 'share', 'share /nope', 'unshare'],
      ...['repo', 'repo a', 'shim', 'grow', 'grow zz', 'reset', 'rm', 'rm a/b'],
      ...['ssh', 'ssh zz', 'screenshot', 'screenshot zz', 'lightdm zz'],
      ...['hibernate-setup', 'hibernate-setup zz', 'shim zz rtcwake'],
    ])
      _vm(line),
  ],
};

/// A story by chance: a few sandboxes, and calls in any order.
List<Step> randomStory(Random random) {
  T one<T>(List<T> of) => of[random.nextInt(of.length)];
  String box() => one(['a', 'a', 'a', 'b', 'c']);
  Step step() => switch (random.nextInt(14)) {
    0 => _vm('new ${box()} ${one(['', '--uefi', '--profile yoga11e'])}'),
    1 => _vm('reset ${box()}'),
    2 => _vm('rm ${one(['b', 'c'])}'),
    3 => _vm('start ${box()}'),
    4 => _vm('list'),
    5 => _vm('grow ${box()}'),
    6 => _vm('wake ${box()}', last: 'arm 1 ${one([0, 1])} 1 off'),
    7 => _vm('shim ${box()} x ${one(['', 'hang'])}'),
    final other => _vm(
      'run ${box()} ${one(['', '', '--uefi', '--bios'])}',
      env: {
        if (other > 10) 'VMBOX_TRANSPORT': one(['ssh', 'serial']),
      },
      last: one([
        ...['echo hi', 'code 3', 'exit 9', 'off 0', 'off 2', 'later 1'],
        ...['dirty 0', 'reset 0', 'hib 0', 'off', 'keep late', 'kill 0'],
      ]),
    ),
  };
  return [
    _vm('new a ${one(['', '--uefi'])}'),
    for (var count = 0; count < 9; count++) step(),
    _vm('list'),
  ];
}

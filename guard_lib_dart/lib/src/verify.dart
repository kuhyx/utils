/// The live test of guard-lib on a real file and real pacman runs, as root.
library;

import 'dart:async';
import 'dart:io';

import 'package:guard_lib/src/conf.dart';
import 'package:guard_lib/src/tools.dart';

const String _target = '/etc/guard-test-file';
const String _guard = 'dummy-test';
const String _block = 'steam-test';
const String _lock = '/etc/guard-lib/blocks/steam-test-lock.json';
const String _harmless = 'cowsay';
const String _blocked = 'sl';

final List<String> _failures = [];
int _passed = 0;
bool _cleaned = false;

Future<void> _step(String title) => say('\n=== $title ===');

/// Says [good] or [bad] and counts it.
Future<void> _check(String good, String bad, {required bool ok}) async {
  if (ok) {
    _passed++;
    await say('  PASS: $good');
  } else {
    _failures.add(bad);
    await say('  FAIL: $bad');
  }
}

Future<bool> _works(String program, List<String> args) async =>
    await show(program, args) == 0;

/// Like [_works], without a word of the program.
Future<bool> _quietly(String program, List<String> args) async =>
    (await ask(program, args, quiet: true)).code == 0;

Future<void> _dropPackage(String package) async {
  if (await _quietly('pacman', ['-Qi', package])) {
    await _quietly('pacman', ['-R', '--noconfirm', package]);
  }
}

Future<void> _cleanUp() async {
  if (_cleaned) return;
  _cleaned = true;
  await _step('Cleanup');
  if (await _quietly('guardctl', ['package-block', 'end', _block])) {
    await say("  ended package-block '$_block'");
  }
  if (await _quietly('guardctl', ['file-guard', 'uninstall', _guard])) {
    await say("  uninstalled file-guard '$_guard'");
  }
  await show('rm', ['-f', _target]);
  await _dropPackage(_blocked);
  await _dropPackage(_harmless);
  await say('  removed $_target, $_harmless, $_blocked');
}

String _content(String path) {
  try {
    return File(path).readAsStringSync().replaceFirst(RegExp(r'\n+$'), '');
  } on FileSystemException {
    return '<missing>';
  }
}

Future<void> _checkLocked(String good, String bad) async {
  final listed = await ask('lsattr', [_target], quiet: true);
  final attrs = listed.text.split(RegExp(r'\s+')).first;
  final ok = attrs.contains('i');
  await _check(good.replaceAll('@', attrs), '$bad (attrs: $attrs)', ok: ok);
}

/// Runs the whole test; [installer] is the install.sh of guard-lib.
Future<void> verifyStage1(String installer) async {
  await requireRoot();
  final signals = [
    for (final signal in [ProcessSignal.sigint, ProcessSignal.sigterm])
      signal.watch().listen((_) async {
        await _cleanUp();
        exit(130);
      }),
  ];
  try {
    await _checkInstall(installer);
    await _checkTamper();
    await _checkUnlock();
    await _checkPacman();
    await _checkBlock();
  } finally {
    await _cleanUp();
    for (final signal in signals) {
      await signal.cancel();
    }
  }
  await say('\n${'=' * 50}');
  await say(
    'Stage 1 live verification: $_passed passed, ${_failures.length} failed',
  );
  if (_failures.isNotEmpty) {
    await say('Failures:');
    for (final failure in _failures) {
      await say('  - $failure');
    }
    throw const Stop(1);
  }
  await say('ALL STAGE 1 LIVE CHECKS PASSED');
}

Future<void> _checkInstall(String installer) async {
  await _step('1. Install guard-lib');
  await _check(
    'install.sh ran cleanly',
    'install.sh failed',
    ok: await _works(installer, []),
  );
  await _step('2. Install file-guard on a throwaway target');
  File(_target).writeAsStringSync('hello\n');
  await _check(
    'file-guard install succeeded',
    'file-guard install failed',
    ok: await _works('guardctl', [
      ...['file-guard', 'install', _guard, '--target', _target],
    ]),
  );
  await _checkLocked(
    'target is immutable after install (attrs: @)',
    'target is NOT immutable after install',
  );
}

Future<void> _checkTamper() async {
  await _step('3. Tamper the target and confirm auto-revert');
  await hush('chattr', ['-i', _target]);
  try {
    File(_target).writeAsStringSync('TAMPERED\n');
  } on FileSystemException catch (error) {
    await warn('$_target: ${error.osError?.message}');
  }
  await show('sleep', ['2']);
  final content = _content(_target);
  await _check(
    'content auto-reverted to canonical after tamper',
    "content did NOT revert (got: '$content')",
    ok: content == 'hello',
  );
  await _checkLocked(
    'target re-locked (immutable) after revert',
    'target NOT re-locked after revert',
  );
}

Future<void> _checkUnlock() async {
  await _step(
    '3b. file-guard unlock: legitimate edit updates canonical and survives '
    're-enforce',
  );
  final folder = Directory.systemTemp.createTempSync('guard-lib-editor');
  final editor = File('${folder.path}/editor')
    ..writeAsStringSync('#!/bin/bash\necho "hello-edited" >"\$1"\n');
  await show('chmod', ['+x', editor.path]);
  // A shell, because only it can give the line and leave the terminal alone.
  final unlocked = await _works('bash', [
    '-c',
    r'EDITOR="$1" guardctl file-guard unlock "$2" <<<"verify-stage1 test"',
    'bash',
    editor.path,
    _guard,
  ]);
  await _check(
    'file-guard unlock completed',
    'file-guard unlock exited non-zero',
    ok: unlocked,
  );
  final content = _content(_target);
  await _check(
    'unlock edit applied to target',
    "unlock edit NOT applied to target (got: '$content')",
    ok: content == 'hello-edited',
  );
  final kept = await ask('guardctl', ['file-guard', 'canonical-path', _guard]);
  final canonical = _content(kept.text);
  await _check(
    'unlock updated canonical to match edit',
    "canonical NOT updated after unlock (got: '$canonical') - legitimate "
        'edits would be reverted by the watcher',
    ok: canonical == 'hello-edited',
  );
  await show('sleep', ['2']);
  final later = _content(_target);
  await _check(
    'edit survives after re-enforce (not reverted)',
    "edit was reverted after unlock (got: '$later')",
    ok: later == 'hello-edited',
  );
  folder.deleteSync(recursive: true);
}

Future<void> _checkPacman() async {
  await _step(
    '4. Confirm a harmless pacman transaction still works (critical: generic '
    'hook must not brick pacman)',
  );
  await say(
    "  (showing pacman's own output live - a slow mirror can take a minute or "
    'two, this is not a hang)',
  );
  await _check(
    'pacman -S $_harmless succeeded',
    'pacman -S $_harmless FAILED - the generic unlock-all/relock-all hook may '
        'be broken',
    ok: await _works('pacman', ['-S', '--noconfirm', '--needed', _harmless]),
  );
  await _check(
    'pacman -R $_harmless succeeded (cleanup)',
    'pacman -R $_harmless failed (test package may be left installed)',
    ok: await _works('pacman', ['-R', '--noconfirm', _harmless]),
  );
}

Future<void> _checkBlock() async {
  await _step('5. package-block: block install of a throwaway package');
  await _check(
    'package-block start succeeded',
    'package-block start failed',
    ok: await _works('guardctl', [
      ...['package-block', 'start', _block, '--package', _blocked],
      ...['--lock-file', _lock, '--days', '1'],
    ]),
  );
  await say(
    '  (expecting this install to be ABORTED by the package-block hook)',
  );
  await _check(
    'pacman -S $_blocked was blocked as expected',
    'pacman -S $_blocked succeeded while blocked (should have been aborted)',
    ok: !await _works('pacman', ['-S', '--noconfirm', _blocked]),
  );
  await _step('6. package-block: end restores normal installs');
  await _check(
    'package-block end succeeded',
    'package-block end failed',
    ok: await _works('guardctl', ['package-block', 'end', _block]),
  );
  await _check(
    'pacman -S $_blocked succeeded after block ended',
    'pacman -S $_blocked FAILED after block ended (should be allowed now)',
    ok: await _works('pacman', ['-S', '--noconfirm', '--needed', _blocked]),
  );
}

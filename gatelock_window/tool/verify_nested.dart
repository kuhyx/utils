/// Both versions of a lock on a real X server that nobody sees.
///
/// Usage: `scripts/verify_nested.sh [WORD]`; with a word, only the cases that
/// have it in their name.
///
/// A widget test cannot say that a lock holds the keyboard and the mouse, or
/// that one that dies gives them back. Each case here runs for the Python lock
/// and for the Dart one, and where two locks meet, for each mix of them. It
/// starts screens of its own, so the screen of whoever runs it is never
/// locked, and its locks queue in a folder of their own.
///
/// Nearly all of a case is a wait for a screen. So they run side by side, and
/// no case waits for what a lock that has ended cannot do any more.
library;

import 'dart:io';
import 'dart:math';

import 'package:gatelock_window/nested.dart';

import 'src/twin.dart';

typedef _Body = Future<void> Function(_Case at);

/// Longer than a lock needs to take back what it lost, or to take what it must
/// not have.
const _settle = Duration(seconds: 3);

/// How many cases run at once.
final int _wide = max(2, min(8, Platform.numberOfProcessors ~/ 2));

/// One case: a screen, a folder, and the checks.
class _Case {
  new(this.screen, this.folder);

  final HiddenScreen screen;
  final String folder;
  final List<Twin> twins = [];

  /// What it says. Cases run side by side, so each says it at its end.
  final List<String> said = [];
  int failed = 0;

  Future<Twin> start(
    Kind kind, {
    String app = 'one',
    int rank = 50,
    List<String> more = const [],
    String? display,
  }) async {
    final twin = await Twin.start(
      kind,
      app,
      rank,
      display: display ?? screen.display,
      folder: folder,
      more: more,
    );
    twins.add(twin);
    return twin;
  }

  void check(String what, {required bool isTrue}) {
    said.add('  ${isTrue ? 'ok     ' : 'FAILED '} $what');
    if (!isTrue) failed++;
  }

  /// Whether another program finds the input free, soon.
  Future<bool> isFree() => becomes(() => screen.other.isHeld == false);

  /// Whether another program finds the input taken, soon, while [by] runs.
  Future<bool> isTaken(Twin by) => by.comes(() => screen.other.isHeld == true);

  Future<void> checkFree(Twin twin, {int code = 0}) async {
    check('${twin.name} ends with $code', isTrue: await twin.ends());
    check('its code is $code (${twin.code})', isTrue: twin.code == code);
    check('the input is free', isTrue: await isFree());
    check('the consoles are back', isTrue: !await screen.consolesOff());
  }

  Future<Twin> locked(Kind kind, {List<String> more = const []}) async {
    final twin = await start(kind, more: more);
    check('${twin.name} locks', isTrue: await twin.locks());
    check('nobody else gets the input', isTrue: await isTaken(twin));
    return twin;
  }

  /// Whether a word that is typed reaches [twin]. The first letters may come
  /// before the window has drawn its field, so it tries again.
  Future<bool> reaches(Twin twin, String word) async {
    for (var left = 8; left > 0 && twin.runs; left--) {
      await screen.type(word);
      if (await twin.comes(
        () => twin.said.any((line) => line == 'TEXT $word'),
        limit: const Duration(seconds: 2),
      )) {
        return true;
      }
    }
    return false;
  }

  Future<void> stop() async {
    for (final twin in twins) {
      if (twin.runs) twin.signal(ProcessSignal.sigkill);
      await twin.ends();
    }
    await screen.stop();
  }
}

Future<void> _word(_Case at, Kind kind) async {
  final lock = await at.locked(kind);
  at.check(
    'the consoles are off',
    isTrue: await lock.comes(at.screen.consolesOff),
  );
  at.check('it gets a word', isTrue: await at.reaches(lock, 'hello'));
  at.check('it gets one that throws', isTrue: await at.reaches(lock, 'boom'));
  await Future<void>.delayed(_settle);
  at.check(
    'it holds on after a failure',
    isTrue: lock.runs && lock.held && await at.isTaken(lock),
  );
  await at.screen.type('open');
  await at.checkFree(lock);
}

Future<void> _click(_Case at, Kind kind) async {
  final lock = await at.locked(kind);
  at.check('it draws a button', isTrue: await _drawn(at, lock));
  await at.screen.click(lock.button!);
  at.check('it gets the click', isTrue: await lock.says('CLICKED'));
  await at.checkFree(lock);
}

/// A lock that gets words also has its button.
Future<bool> _drawn(_Case at, Twin lock) async =>
    await at.reaches(lock, 'ready') && lock.button != null;

Future<void> _stopped(_Case at, Kind kind) async {
  final lock = await at.locked(kind);
  lock.signal(ProcessSignal.sigterm);
  await at.checkFree(lock);
}

Future<void> _killed(_Case at, Kind kind, Kind next) async {
  final lock = await at.locked(kind);
  final after = await at.start(next, app: 'two', rank: 40);
  await Future<void>.delayed(_settle);
  at.check(
    '${after.name} waits',
    isTrue: after.runs && !after.said.contains('ARMED'),
  );
  lock.signal(ProcessSignal.sigkill);
  at
    ..check('${lock.name} is dead', isTrue: await lock.ends())
    ..check('${after.name} locks', isTrue: await after.locks())
    ..check('nobody else gets it', isTrue: await at.isTaken(after));
  after.signal(ProcessSignal.sigterm);
  await at.checkFree(after);
}

Future<void> _late(_Case at, Kind kind) async {
  at.screen.other.take();
  final lock = await at.start(kind);
  at.check(
    '${lock.name} covers the screen',
    isTrue: await lock.comes(at.screen.isCovered),
  );
  await Future<void>.delayed(_settle);
  at.check('it knows that it has no input', isTrue: lock.runs && !lock.held);
  at.screen.other.letGo();
  at
    ..check('it takes the input', isTrue: await lock.comes(() => lock.held))
    ..check('nobody else gets it', isTrue: await at.isTaken(lock));
  // The Tk lock asks for the focus once, and that was while it had no keys.
  if (kind == Kind.python) await _clickField(at, lock);
  at.check('it gets a word', isTrue: await at.reaches(lock, 'hello'));
  await at.screen.type('open');
  await at.checkFree(lock);
}

/// Clicks on the field of [lock], which is above its button.
Future<void> _clickField(_Case at, Twin lock) async {
  await lock.comes(() => lock.button != null);
  final (x, y) = lock.button!;
  await at.screen.click((x, y - HiddenScreen.height ~/ 10));
}

Future<void> _unplugged(_Case at, Kind kind) async {
  at.screen.other.plug(1, on: true);
  final lock = await at.locked(kind);
  at.check('it gets a word', isTrue: await at.reaches(lock, 'both'));
  final before = lock.button;
  at.screen.other.plug(0, on: false);
  await Future<void>.delayed(_settle);
  at
    ..check(
      'the button is on the other monitor',
      isTrue: await lock.comes(
        () => (lock.button?.$1 ?? 0) > HiddenScreen.width,
      ),
    )
    ..check('nobody else gets the input', isTrue: await at.isTaken(lock));
  // The Tk lock forgets who had the keys when their monitor goes, until its
  // user clicks on a field.
  if (kind == Kind.python) await _clickField(at, lock);
  at
    ..check('it still gets words', isTrue: await at.reaches(lock, 'right'))
    ..screen.other.plug(1, on: false);
  await Future<void>.delayed(_settle);
  at
    ..check(
      'it holds on in the dark',
      isTrue: lock.runs && await at.isTaken(lock),
    )
    ..screen.other.plug(0, on: true);
  await Future<void>.delayed(_settle);
  at
    ..check(
      'the button is back',
      isTrue: await lock.comes(() => lock.button == before),
    )
    ..check('it gets words again', isTrue: await at.reaches(lock, 'left'));
  await at.screen.click(lock.button!);
  await at.checkFree(lock);
}

Future<void> _stronger(_Case at, Kind kind, Kind next) async {
  final weak = await at.locked(kind);
  final strong = await at.start(next, app: 'two', rank: 90);
  at
    ..check('the stronger ${strong.name} locks', isTrue: await strong.locks())
    ..check('${weak.name} stepped back', isTrue: weak.runs && !weak.held)
    ..check('it gets a word', isTrue: await at.reaches(strong, 'hello'))
    ..check(
      'the weaker one does not',
      isTrue: !weak.said.contains('TEXT hello'),
    );
  await at.screen.type('open');
  at
    ..check('the stronger one ends', isTrue: await strong.ends())
    ..check('its code is 0', isTrue: strong.code == 0)
    ..check(
      'the weaker one comes back',
      isTrue: await weak.comes(() => weak.held),
    )
    ..check('nobody else gets the input', isTrue: await at.isTaken(weak))
    ..check(
      'the consoles are off again',
      isTrue: await weak.comes(
        at.screen.consolesOff,
        limit: const Duration(seconds: 45),
      ),
    )
    ..check('it gets a word', isTrue: await at.reaches(weak, 'again'));
  await at.screen.type('open');
  await at.checkFree(weak);
}

Future<void> _keymap(_Case at, Kind kind) async {
  final lock = await at.locked(kind);
  at.check(
    'the consoles are off',
    isTrue: await lock.comes(at.screen.consolesOff),
  );
  await at.screen.resetKeymap();
  at.check(
    'they are off again after a new keymap',
    isTrue: await lock.comes(
      at.screen.consolesOff,
      limit: const Duration(seconds: 45),
    ),
  );
  lock.signal(ProcessSignal.sigterm);
  await at.checkFree(lock);
}

Future<void> _deadSync(_Case at, Kind kind) async {
  final credit = File('${at.folder}/credit')..writeAsStringSync('broken');
  final lock = await at.locked(kind, more: ['--credit', credit.path]);
  // Longer than two looks at the file.
  await Future<void>.delayed(const Duration(seconds: 7));
  at
    ..check(
      'it holds on while the sync fails',
      isTrue: lock.runs && await at.isTaken(lock),
    )
    ..check('it still gets words', isTrue: await at.reaches(lock, 'hello'));
  credit.writeAsStringSync('yes');
  await at.checkFree(lock);
}

/// Only Dart: the Python watch asks on the thread that draws, so an answer
/// that never comes stops the window. No app of ours has such a sync there.
Future<void> _hangingSync(_Case at) async {
  final credit = File('${at.folder}/credit')..writeAsStringSync('hang');
  final lock = await at.locked(Kind.dart, more: ['--credit', credit.path]);
  await Future<void>.delayed(const Duration(seconds: 7));
  at.check('it draws a button', isTrue: await _drawn(at, lock));
  await at.screen.click(lock.button!);
  await at.checkFree(lock);
}

/// Only Dart: Python waits for its teardown for ever.
Future<void> _hangingClose(_Case at) async {
  final lock = await at.locked(Kind.dart, more: ['--stuck-close']);
  lock.signal(ProcessSignal.sigterm);
  await Future<void>.delayed(_settle);
  at
    ..check('it waits for its teardown', isTrue: lock.runs)
    ..check(
      'but not for ever',
      isTrue: await lock.ends(const Duration(seconds: 15)),
    );
  await at.checkFree(lock);
}

/// Only Dart: in Python each app has its own way to do this.
Future<void> _study(_Case at) async {
  final lock = await at.locked(Kind.dart);
  at
    ..check('it gets the word', isTrue: await at.reaches(lock, 'study'))
    ..check('it shows the strip', isTrue: await lock.says('STRIP'))
    ..check('the input is free', isTrue: await at.isFree())
    ..check('it comes back', isTrue: await at.isTaken(lock));
  await at.screen.type('open');
  await at.checkFree(lock);
}

Future<void> _serverDies(_Case at, Kind kind) async {
  final lock = await at.locked(kind);
  await at.screen.stop();
  at
    ..check(
      '${lock.name} ends with its server',
      isTrue: await lock.ends(const Duration(seconds: 10)),
    )
    ..check(
      'its code is not that of a passed lock (${lock.code})',
      isTrue: lock.code != 0,
    );
}

Future<void> _noServer(_Case at, Kind kind) async {
  final lock = await at.start(kind, display: ':987');
  await Future<void>.delayed(_settle);
  at.check(
    '${lock.name} does not pass (${lock.code})',
    isTrue: lock.code != 0 && !lock.said.contains('ARMED'),
  );
}

Map<String, _Body> _cases() => {
  for (final kind in Kind.values) ...{
    'a typed word opens ${kind.name}': (at) => _word(at, kind),
    'a click opens ${kind.name}': (at) => _click(at, kind),
    'SIGTERM ends ${kind.name}': (at) => _stopped(at, kind),
    'another program has the input before ${kind.name}': (at) =>
        _late(at, kind),
    'monitors go and come under ${kind.name}': (at) => _unplugged(at, kind),
    'a new keymap under ${kind.name}': (at) => _keymap(at, kind),
    'a dead sync under ${kind.name}': (at) => _deadSync(at, kind),
    'the X server dies under ${kind.name}': (at) => _serverDies(at, kind),
    'no X server for ${kind.name}': (at) => _noServer(at, kind),
    for (final next in Kind.values) ...{
      'kill -9 of ${kind.name}, then ${next.name}': (at) =>
          _killed(at, kind, next),
      'a stronger ${next.name} over ${kind.name}': (at) =>
          _stronger(at, kind, next),
    },
  },
  'a sync that never answers under dart': _hangingSync,
  'a teardown that never ends in dart': _hangingClose,
  'study mode of dart': _study,
};

/// Runs a case, and says how it went. Whether it holds.
Future<bool> _run(String name, _Body body, String folder) async {
  final spent = Stopwatch()..start();
  Directory(folder).createSync();
  final at = _Case(await HiddenScreen.start(), folder);
  try {
    await body(at);
  } on Object catch (error, stack) {
    // The other cases go on.
    at.check('$error\n$stack', isTrue: false);
  } finally {
    await at.stop();
  }
  stdout.writeln('$name (${spent.elapsed.inSeconds} s)');
  at.said.forEach(stdout.writeln);
  if (at.failed == 0) return true;
  for (final twin in at.twins) {
    stdout.writeln('  ${twin.name} said ${twin.said}, and logged:');
    twin.log.map((line) => '    $line').forEach(stdout.writeln);
  }
  return false;
}

Future<void> main(List<String> args) async {
  final wanted = args.join(' ');
  final left = [
    for (final (index, MapEntry(:key, :value)) in _cases().entries.indexed)
      if (key.contains(wanted)) (name: key, body: value, index: index),
  ];
  if (left.isEmpty) {
    stderr.writeln('verify_nested: no case has "$wanted" in its name');
    exit(2);
  }
  final count = left.length;
  final folder = Directory.systemTemp.createTempSync('verify_nested.');
  var bad = 0;
  Future<void> work() async {
    while (left.isNotEmpty) {
      final (:name, :body, :index) = left.removeAt(0);
      if (!await _run(name, body, '${folder.path}/$index')) bad++;
    }
  }

  await Future.wait([for (var i = 0; i < _wide; i++) work()]);
  folder.deleteSync(recursive: true);
  stdout.writeln(bad == 0 ? 'all $count cases hold' : '$bad FAILED');
  exit(bad == 0 ? 0 : 1);
}

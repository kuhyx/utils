@TestOn('linux')
library;

import 'dart:io';

import 'package:earned_time/earned_time.dart';
import 'package:gatelock/gatelock.dart';
import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';

import 'evening_support.dart';
import 'twin.dart';

void main() {
  late EveningHome home;
  setUp(() => home = EveningHome());

  Future<(int, String)> pending([EveningChain? chain]) async {
    final lines = <String>[];
    final code = await (chain ?? home.chain()).pending(lines.add);
    return (code, lines.join('|'));
  }

  /// Runs the chain; a gate pays its rung if its next code is 0.
  Future<(int, String)> run([
    Map<String, List<int?>> codes = const {},
    void Function(Duration)? timed,
  ]) async {
    final chain = home.chain();
    final ran = <String>[];
    final code = await chain.run((command, timeout) async {
      final rung = chain.gateCommands.entries
          .singleWhere((entry) => '${entry.value}' == '$command')
          .key;
      ran.add(rung);
      timed?.call(timeout);
      final code = codes[rung] == null ? 0 : codes[rung]!.first;
      if (code == 0) home.pay(rung);
      return code;
    });
    return (code, ran.join(' '));
  }

  group('pending', () {
    test('names what is unpaid, in order', () async {
      for (final rung in kEveningChain) {
        home.write(rung, []);
      }
      expect(await pending(), (0, 'reading tutor leetcode'));
      home.payAll();
      expect(await pending(), (1, ''));
    });

    test('the tutor needs the whole quota', () async {
      home
        ..payAll()
        ..write('tutor', [tutorRow(14)]);
      expect(await pending(), (0, 'tutor'));
    });

    test('a free day, a sick day and the late evening ask nothing', () async {
      await home.free.mark(day);
      expect(await pending(), (1, ''));
      home = EveningHome();
      await home.sick.add(day);
      expect(await pending(), (1, ''));
      home = EveningHome()..now = DateTime(2026, 11, 17, 23);
      expect(await pending(), (1, ''));
    });

    test('what cannot be read fails closed', () async {
      home
        ..payAll()
        ..ledger('leetcode').writeAsStringSync('{bad');
      expect(await pending(), (2, ''));
      home
        ..payAll()
        ..keyFile.deleteSync();
      expect(await pending(), (2, ''));
    });

    test('a charge that pays nothing settles only its own day', () async {
      home.payAll();
      for (final (row, answer) in [
        (chargeRow('outage'), (1, '')),
        (chargeRow('escape'), (1, '')),
        (chargeRow('escape', const Day(2026, 11, 16)), (0, 'leetcode')),
        ({...chargeRow('escape'), 'hmac': '0' * 64}, (0, 'leetcode')),
      ]) {
        home.write('leetcode', [row]);
        expect(await pending(), answer);
      }
    });

    test('a rung that the registry has not is not asked', () async {
      final all = EarnedTime(focus: (_) => null).earnersFor(day);
      final chain = home.chain(
        earned: EarnedTime(
          focus: (_) => null,
          log: ignore,
          oldRegistry: [
            for (final earner in all)
              if (earner.name != 'reading') earner,
          ],
          tutorRegistry: [
            for (final earner in all)
              if (earner.name != 'reading') earner,
          ],
        ),
      );
      home
        ..write('leetcode', [])
        ..write('tutor', []);
      expect(await pending(chain), (0, 'tutor leetcode'));
    });
  });

  group('run', () {
    test('shows book, tutor and LeetCode, and only the unpaid', () async {
      expect(await run(), (0, kEveningChain.join(' ')));
      expect(await run(), (0, ''));
      home.write('tutor', []);
      expect(await run(), (0, 'tutor'));
    });

    test('ends when the user ends the evening or X is gone', () async {
      expect(
        await run({
          'tutor': [10],
        }),
        (0, 'reading tutor'),
      );
      home = EveningHome();
      expect(
        await run({
          'reading': [3],
        }),
        (3, 'reading'),
      );
    });

    test('skips one failed gate and stops after two', () async {
      expect(
        await run({
          'reading': [7],
        }),
        (1, kEveningChain.join(' ')),
      );
      home = EveningHome();
      expect(
        await run({
          'reading': [7],
          'tutor': [-9],
        }),
        (1, 'reading tutor'),
      );
    });

    test('never spins on a gate that says 0 and pays nothing', () async {
      var calls = 0;
      expect(await home.chain().run((_, _) async => ++calls < 50 ? 0 : 99), 1);
      expect(calls, 2);
    });

    test('a gate has until the cutoff', () async {
      Duration? given;
      final cutoff = home.chain().cutoffFor(day);
      expect(
        await run({
          'reading': [null],
        }, (time) => given = time),
        (0, 'reading'),
      );
      expect(given, Duration(minutes: cutoff - (20 * 60 + 30)));
      home.now = DateTime(2026, 11, 17, 23);
      expect(await run(), (0, ''));
    });

    test('shows the gate of a rung that it cannot check', () async {
      home
        ..payAll()
        ..ledger('leetcode').writeAsStringSync('{bad');
      expect(
        await run({
          'leetcode': [7],
        }),
        (1, 'leetcode'),
      );
    });
  });

  group('the command', () {
    Future<(int, List<String>, List<String>)> main(
      List<String> args, [
      EveningChain Function()? open,
    ]) async {
      final out = <String>[];
      final err = <String>[];
      final code = await eveningChainMain(
        args,
        open: open ?? home.chain,
        say: out.add,
        complain: err.add,
        runner: (_, _) async => fail('no gate may run'),
      );
      return (code, out, err);
    }

    test('answers pending and run', () async {
      home
        ..payAll()
        ..write('reading', []);
      expect((await main(['pending'])).$2, ['reading']);
      home.payAll();
      expect((await main(['run'])).$1, 0);
    });

    test('a failure is 2 for pending and 1 for run', () async {
      EveningChain broken() => throw StateError('registry exploded');
      final (code, _, errors) = await main(['pending'], broken);
      expect(code, 2);
      expect(errors.single, contains('registry exploded'));
      expect((await main(['run'], broken)).$1, 1);
    });

    test('a wrong call never reads as "nothing to do"', () async {
      for (final args in [
        <String>[],
        ['x'],
        ['pending', 'run'],
      ]) {
        expect((await main(args)).$1, 2);
      }
    });
  });

  group('runGate', () {
    test('gives the exit code of the gate', () async {
      const long = Duration(minutes: 1);
      expect(await runGate(['sh', '-c', 'exit 10'], long), 10);
      expect(await runGate(['/no/such/gate'], long, warn: ignore), 127);
    });

    test('asks a gate to end, and lets it write first', () async {
      final note = File('${home.dir.path}/note');
      final asked = runGate(
        [
          'sh',
          '-c',
          r'trap "echo charge > $0; exit 0" TERM; while :; do sleep 0.01; done',
          note.path,
        ],
        const Duration(seconds: 2),
        warn: ignore,
      );
      expect(await asked, null);
      expect(note.readAsStringSync(), 'charge\n');
    });

    test('kills a gate that stays', () async {
      final note = File('${home.dir.path}/note');
      await runGate(
        [
          'sh',
          '-c',
          r'trap "" TERM; echo $$ > $0; while :; do sleep 0.01; done',
          note.path,
        ],
        const Duration(seconds: 1),
        grace: const Duration(milliseconds: 200),
        warn: ignore,
      );
      final pid = note.readAsStringSync().trim();
      expect(Directory('/proc/$pid').existsSync(), false);
    });
  });
}

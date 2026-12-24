import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:fuzzy_search/fuzzy_search.dart';
import 'package:test/test.dart';

final Map<String, dynamic> _cases = switch (jsonDecode(
  File('test/cases.json').readAsStringSync(),
)) {
  final Map<String, dynamic> cases => cases,
  _ => throw const FormatException('cases.json'),
};

final List<String> _items = List.from(_cases['items'] as List<dynamic>);

void main() {
  for (final (name, find) in [
    ('search', (String typed) => fuzzySearch(typed, _items, (item) => [item])),
    ('filter', (String typed) => fuzzyFilter(typed, _items, (item) => [item])),
  ]) {
    group(name, () {
      for (final row in List<Map<String, dynamic>>.from(
        _cases[name] as List<dynamic>,
      )) {
        test('${row['why']}: "${row['typed']}"', () {
          final found = find(row['typed'] as String);
          if (row['only'] case final only?) expect(found, only);
          if (row['first'] case final first?) expect(found.first, first);
          if (row['count'] case final int count) {
            expect(found, hasLength(count));
          }
          if (row['has'] case final List<dynamic> has) {
            expect(found, containsAll(has));
          }
        });
      }

      test('is never empty, whatever is typed', () {
        final random = Random(7);
        const signs = 'abcxyz 0129,.-?!"\\(*[ąłżéя字🔥\n';
        for (var i = 0; i < 2000; i++) {
          final typed = String.fromCharCodes([
            for (var j = random.nextInt(14); j >= 0; j--)
              signs.codeUnitAt(random.nextInt(signs.length)),
          ]);
          expect(find(typed), isNotEmpty, reason: '"$typed"');
        }
      });
    });
  }

  test('an empty list stays empty', () {
    expect(fuzzySearch('a', <String>[], (item) => [item]), isEmpty);
    expect(fuzzyFilter('a', <String>[], (item) => [item]), isEmpty);
  });

  test(
    'looks in every text of an item, and words may be in different ones',
    () {
      const people = [
        (name: 'Jan Nowak', note: null, town: 'Kalisz'),
        (name: 'Anna Nowak', note: 'dentist', town: 'Konin'),
        (name: 'Anna Lis', note: 'plumber', town: 'Kalisz'),
      ];
      List<String> find(String typed) => [
        for (final person in fuzzySearch(
          typed,
          people,
          (person) => [person.name, person.note, person.town],
        ))
          person.name,
      ];
      expect(find('plubmer'), ['Anna Lis']);
      expect(find('kalisz nowak').first, 'Jan Nowak');
      expect(find('anna konin').first, 'Anna Nowak');
    },
  );

  test('equal matches keep the order of the list', () {
    expect(fuzzySearch('tea', ['tea b', 'tea a'], (item) => [item]), [
      'tea b',
      'tea a',
    ]);
  });

  test('an item with no text at all can be the only one', () {
    expect(fuzzySearch('x', [1], (_) => [null, '']), [1]);
    expect(fuzzyFilter('x', [1], (_) => []), [1]);
  });

  test('stays quick on long texts', () {
    final notes = [for (var i = 0; i < 300; i++) 'lorem ipsum dolor $i ' * 100];
    final watch = Stopwatch()..start();
    fuzzySearch('ipsun dolro', notes, (note) => [note]);
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
  });
}

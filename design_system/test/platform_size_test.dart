import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Material makes some controls smaller on a PC. One look means one size.
void main() {
  final controls = <String, Widget Function()>{
    'FilterChip': () => FilterChip(label: const Text('A'), onSelected: (_) {}),
    'ChoiceChip': () =>
        ChoiceChip(label: const Text('A'), selected: true, onSelected: (_) {}),
    'ActionChip': () => ActionChip(label: const Text('A'), onPressed: () {}),
    'InputChip': () => InputChip(label: const Text('A'), onDeleted: () {}),
    'Chip': () => const Chip(label: Text('A')),
    'Checkbox': () => Checkbox(value: true, onChanged: (_) {}),
    'Radio': () => RadioGroup<int>(
      groupValue: 1,
      onChanged: (_) {},
      child: const Radio<int>(value: 1),
    ),
    'Switch': () => Switch(value: true, onChanged: (_) {}),
    'FilledButton': () =>
        FilledButton(onPressed: () {}, child: const Text('A')),
    'IconButton': () =>
        IconButton(onPressed: () {}, icon: const Icon(Icons.add)),
    'ListTile': () => const ListTile(title: Text('A')),
    'TextField': () => const TextField(),
  };
  const box = Key('box');

  Future<List<Size>> sizes(WidgetTester tester, Widget control) async {
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        theme: buildDarkTheme(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              child: Column(
                children: [KeyedSubtree(key: box, child: control)],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    final drawn = find.descendant(
      of: find.byKey(box),
      matching: find.byType(Material),
    );
    return [
      tester.getSize(find.byKey(box)),
      for (final part in drawn.evaluate()) part.size!,
    ];
  }

  for (final MapEntry(key: name, value: control) in controls.entries) {
    testWidgets('$name has one size on a phone and a PC', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final phone = await sizes(tester, control());
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      final pc = await sizes(tester, control());
      debugDefaultTargetPlatformOverride = null;

      expect(pc, phone);
    });
  }

  for (final name in [
    'FilterChip',
    'ChoiceChip',
    'ActionChip',
    'InputChip',
    'Chip',
  ]) {
    testWidgets('$name is 32 high with its line, like a button', (
      tester,
    ) async {
      final drawn = await sizes(tester, controls[name]!());

      expect(drawn[1].height, 32);
    });
  }
}

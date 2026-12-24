import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pump(WidgetTester tester, ThemeData theme, Widget child) =>
    tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(body: Center(child: child)),
      ),
    );

void main() {
  for (final platform in [TargetPlatform.android, TargetPlatform.linux]) {
    testWidgets('a field is as high as a button on $platform', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      for (final decoration in const [
        InputDecoration(),
        InputDecoration(labelText: 'Name'),
        InputDecoration(hintText: 'Find', prefixIcon: Icon(Icons.search)),
      ]) {
        await _pump(
          tester,
          buildDarkTheme(),
          TextField(decoration: decoration),
        );
        expect(tester.getSize(find.byType(TextField)).height, 48);
      }
      debugDefaultTargetPlatformOverride = null;
    });
  }

  for (final theme in [buildDarkTheme(), buildLightTheme()]) {
    final scheme = theme.colorScheme;
    final faded = scheme.outline.withValues(alpha: 0.5);

    testWidgets('a disabled field has a faded line, ${scheme.brightness}', (
      tester,
    ) async {
      final border = theme.inputDecorationTheme.disabledBorder;
      expect((border! as OutlineInputBorder).borderSide.color, faded);
    });

    test('a disabled outlined button fades its line, ${scheme.brightness}', () {
      final side = theme.outlinedButtonTheme.style!.side!;
      expect(side.resolve({WidgetState.disabled})!.color, faded);
      expect(side.resolve({})!.color, scheme.outline);
    });
  }
}

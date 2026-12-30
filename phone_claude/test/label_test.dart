import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phone_claude/phone_claude.dart';

void main() {
  testWidgets('the label names who answered, in both languages', (
    tester,
  ) async {
    Future<void> show(AnsweredBy by, [String? language]) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AnsweredByLabel(by, languageCode: language)),
      ),
    );

    await show(AnsweredBy.desktop);
    expect(find.byType(Text), findsNothing);
    await show(AnsweredBy.phoneClaude);
    expect(find.text('Claude'), findsOneWidget);
    await show(AnsweredBy.phoneClaude, 'pl');
    expect(find.text('Claude'), findsOneWidget);
    await show(AnsweredBy.phoneModel);
    expect(find.text('Check'), findsOneWidget);
    await show(AnsweredBy.phoneModel, 'pl');
    expect(find.text('Sprawdź'), findsOneWidget);
  });
}

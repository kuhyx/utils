import 'package:design_system/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuhy_credit_example/main.dart';

void main() {
  testWidgets('the demo holds WCAG 2.2 AAA', (tester) async {
    await tester.pumpWidget(const CreditDemo());
    await tester.pump();
    await expectWcagAaa(tester);
  });
}

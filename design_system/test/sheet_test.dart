import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _handle = Offset(200, 24);

/// The height of the sheet as a share of the page.
double share(WidgetTester tester) =>
    tester
        .getSize(
          find
              .descendant(
                of: find.byType(AppSheet),
                matching: find.byType(Material),
              )
              .first,
        )
        .height /
    tester.getSize(find.byType(Scaffold)).height;

Offset handleOf(WidgetTester tester) =>
    tester.getTopLeft(
      find
          .descendant(
            of: find.byType(AppSheet),
            matching: find.byType(Material),
          )
          .first,
    ) +
    _handle;

Future<void> open(WidgetTester tester, {Size size = const Size(400, 800)}) {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
  return tester.pumpWidget(
    MaterialApp(
      theme: buildDarkTheme(),
      home: Scaffold(
        body: Stack(
          children: [
            AppSheet(
              builder: (_, controller) => ListView(
                controller: controller,
                children: [
                  for (var i = 0; i < 40; i++) ListTile(title: Text('Trip $i')),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('a tap on the handle opens the sheet and puts it back', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    expect(share(tester), closeTo(0.5, 0.01));
    expect(
      tester.getSemantics(find.bySemanticsLabel('Expand')),
      isSemantics(isButton: true, hasTapAction: true),
    );
    await tester.tapAt(handleOf(tester));
    await tester.pumpAndSettle();
    expect(share(tester), closeTo(AppSheet.most, 0.01));
    expect(find.bySemanticsLabel('Collapse'), findsOneWidget);
    await tester.tapAt(handleOf(tester));
    await tester.pumpAndSettle();
    expect(share(tester), closeTo(0.5, 0.01));
    semantics.dispose();
  });

  testWidgets('a slow drag of the handle ends at the nearest height', (
    tester,
  ) async {
    await open(tester);
    await tester.timedDragFrom(
      handleOf(tester),
      const Offset(0, 240),
      const Duration(seconds: 8),
    );
    await tester.pumpAndSettle();
    expect(share(tester), closeTo(AppSheet.least, 0.01));
    await tester.timedDragFrom(
      handleOf(tester),
      const Offset(0, -60),
      const Duration(seconds: 8),
    );
    await tester.pumpAndSettle();
    expect(share(tester), closeTo(AppSheet.least, 0.01));
  });

  testWidgets('a flick of the handle goes one height on', (tester) async {
    await open(tester);
    await tester.flingFrom(handleOf(tester), const Offset(0, -60), 1500);
    await tester.pumpAndSettle();
    expect(share(tester), closeTo(AppSheet.most, 0.01));
    await tester.flingFrom(handleOf(tester), const Offset(0, 60), 1500);
    await tester.pumpAndSettle();
    expect(share(tester), closeTo(0.5, 0.01));
    await tester.flingFrom(handleOf(tester), const Offset(0, 400), 1500);
    await tester.pumpAndSettle();
    expect(share(tester), closeTo(AppSheet.least, 0.01));
  });

  testWidgets('a drag on the list moves the sheet, then the list', (
    tester,
  ) async {
    await open(tester);
    await tester.drag(find.text('Trip 1'), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(share(tester), closeTo(AppSheet.most, 0.01));
    await tester.drag(find.text('Trip 5'), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.text('Trip 0'), findsNothing);
  });

  testWidgets('a very low screen does not overflow', (tester) async {
    await open(tester, size: const Size(700, 200));
    await tester.timedDragFrom(
      handleOf(tester),
      const Offset(0, 90),
      const Duration(seconds: 8),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(share(tester), closeTo(AppSheet.least, 0.01));
  });
}

import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _body = SizedBox.expand(key: Key('body'));
const _search = IconButton(
  onPressed: null,
  tooltip: 'Search',
  icon: Icon(Icons.search),
);

Future<void> _show(
  WidgetTester tester,
  Widget page, {
  Size size = const Size(400, 800),
  ThemeData? theme,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1
    ..padding = const FakeViewPadding(top: 30);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(theme: theme ?? buildLightTheme(), home: page),
  );
}

void main() {
  testWidgets('the content starts right under the clock', (tester) async {
    await _show(tester, const AppPage(name: 'Settings', body: _body));
    expect(find.byType(AppBar), findsNothing);
    expect(tester.getRect(find.byKey(const Key('body'))).top, 30);
    expect(find.text('Settings'), findsNothing);
    expect(find.bySemanticsLabel('Settings'), findsOneWidget);
  });

  testWidgets('the actions take no height from the content', (tester) async {
    await _show(tester, const AppPage(actions: [_search], body: _body));
    final body = tester.getRect(find.byKey(const Key('body')));
    final search = tester.getRect(find.byTooltip('Search'));
    expect(body, const Rect.fromLTRB(0, 30, 400, 800));
    expect(search.bottom, greaterThan(800 - AppPage.room.bottom));
    expect(search.top, greaterThanOrEqualTo(800 - AppPage.room.bottom));
    expect(search.right, greaterThan(350));
  });

  testWidgets('many actions stay on a narrow page', (tester) async {
    await _show(
      tester,
      AppPage(actions: List.filled(9, _search), body: _body),
      size: const Size(320, 640),
    );
    expect(tester.takeException(), isNull);
    for (final button in find.byType(IconButton).evaluate()) {
      final at = tester.getRect(find.byWidget(button.widget).first);
      expect(at.left, greaterThanOrEqualTo(0));
      expect(at.right, lessThanOrEqualTo(320));
    }
  });

  testWidgets('the main action stands over the others', (tester) async {
    await _show(
      tester,
      AppPage(
        actions: const [_search],
        floatingActionButton: AppButton.floating(
          icon: Icons.add,
          label: 'New',
          onPressed: () {},
        ),
        body: _body,
      ),
    );
    expect(
      tester.getRect(find.byTooltip('New')).bottom,
      lessThan(tester.getRect(find.byTooltip('Search')).top),
    );
  });

  for (final (width, beside) in [(400.0, false), (900.0, true)]) {
    testWidgets('at $width px the actions are beside the tabs: $beside', (
      tester,
    ) async {
      await _show(
        tester,
        AppPage(
          actions: const [_search],
          tabs: AppPlaces(
            destinations: const [
              NavigationDestination(icon: Icon(Icons.home), label: 'Home'),
              NavigationDestination(icon: Icon(Icons.list), label: 'List'),
            ],
            selectedIndex: 0,
            onDestinationSelected: (_) {},
          ),
          body: _body,
        ),
        size: Size(width, 800),
      );
      final search = tester.getRect(find.byTooltip('Search'));
      final body = tester.getRect(find.byKey(const Key('body')));
      expect(search.bottom <= body.top, beside);
    });
  }

  for (final (platform, shown) in [
    (TargetPlatform.android, false),
    (TargetPlatform.linux, true),
  ]) {
    testWidgets('a way back on ${platform.name}: $shown', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      await _show(tester, const AppPage(body: Text('first')));
      expect(find.byType(BackButton), findsNothing);
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .push(
            MaterialPageRoute<void>(
              builder: (_) => const AppPage(body: Text('second')),
            ),
          )
          .ignore();
      await tester.pumpAndSettle();
      expect(find.byType(BackButton), shown ? findsOneWidget : findsNothing);
      if (shown) {
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.text('first'), findsOneWidget);
      }
      debugDefaultTargetPlatformOverride = null;
    });
  }

  for (final (theme, icons) in [
    (buildLightTheme(), Brightness.dark),
    (buildDarkTheme(), Brightness.light),
  ]) {
    testWidgets('the clock is ${icons.name} on ${theme.brightness.name}', (
      tester,
    ) async {
      await _show(tester, const AppPage(body: _body), theme: theme);
      expect(SystemChrome.latestStyle?.statusBarIconBrightness, icons);
    });
  }
}

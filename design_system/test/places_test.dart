import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _places = [
  NavigationDestination(
    icon: Icon(Icons.home_outlined),
    selectedIcon: Icon(Icons.home),
    label: 'Home',
  ),
  NavigationDestination(icon: Icon(Icons.search), label: 'Find'),
  NavigationDestination(icon: Icon(Icons.settings), label: ''),
];

class _App extends StatefulWidget {
  const _App({this.places = _places, this.isFixed = false});

  final List<NavigationDestination> places;
  final bool isFixed;

  @override
  State<_App> createState() => _AppState();
}

class _AppState extends State<_App> {
  int at = 0;

  void go(int to) => setState(() => at = to);

  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: buildDarkTheme(),
    home: Scaffold(
      appBar: AppBar(
        title: const Text('App'),
        bottom: AppPlaces(
          destinations: widget.places,
          selectedIndex: at,
          onDestinationSelected: widget.isFixed ? (_) {} : go,
        ),
      ),
    ),
  );
}

int _marked(WidgetTester tester) =>
    tester.widget<TabBar>(find.byType(TabBar)).controller!.index;

void main() {
  testWidgets('a tap opens a place, and the app can open one too', (
    tester,
  ) async {
    await tester.pumpWidget(const _App());
    expect(tester.getSize(find.byType(AppPlaces)).height, AppButtonSize.touch);
    expect(find.byIcon(Icons.home), findsOneWidget);
    await tester.tap(find.text('Find'));
    await tester.pumpAndSettle();
    expect(_marked(tester), 1);
    expect(find.byIcon(Icons.home_outlined), findsOneWidget);
    tester.state<_AppState>(find.byType(_App)).go(2);
    await tester.pumpAndSettle();
    expect(_marked(tester), 2);
  });

  testWidgets('a place that opens a page of its own is not marked', (
    tester,
  ) async {
    await tester.pumpWidget(const _App(isFixed: true));
    await tester.tap(find.byIcon(Icons.settings));
    await tester.pumpAndSettle();
    expect(_marked(tester), 0);
  });

  testWidgets('a place can go', (tester) async {
    await tester.pumpWidget(const _App());
    await tester.pumpWidget(_App(places: _places.sublist(0, 2)));
    await tester.pumpAndSettle();
    expect(find.byType(Tab), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });
}

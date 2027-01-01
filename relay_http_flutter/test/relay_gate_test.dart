import 'package:crdt_sync/crdt_sync.dart' show InMemoryCredentialStore;
import 'package:design_system/design_system.dart';
import 'package:design_system/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:relay_http_flutter/relay_http_flutter.dart';
import 'package:rtdb_relay/rtdb_relay.dart';

RelayDoor door(RelayFirebaseConfig config) {
  final web = MockClient((_) async => http.Response('null', 200));
  final auth = RelayAuth(
    config: config,
    googleToken: ({required serverClientId}) async => null,
    store: InMemoryCredentialStore(),
    httpClient: web,
  );
  final rtdb = RtdbClient(
    layout: relayHttpLayout('demo/v1'),
    databaseUrl: config.databaseUrl,
    idToken: auth.idToken,
    httpClient: web,
    sealRequired: true,
  );
  return RelayDoor(
    config: config,
    auth: auth,
    gate: E2eGate(client: rtdb),
    client: RelayHttpClient(client: rtdb),
  );
}

Future<void> show(WidgetTester tester, RelayFirebaseConfig config) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildLightTheme(),
      darkTheme: buildDarkTheme(),
      home: RelayGate(
        door: door(config),
        builder: (_, _) => const Text('the app'),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('without a sign-in the app stays shut', (tester) async {
    await show(
      tester,
      const RelayFirebaseConfig(
        apiKey: 'key',
        databaseUrl: 'https://fake',
        syncUid: 'uid',
        serverClientId: 'id',
      ),
    );
    expect(find.text('Login'), findsOneWidget);
    expect(find.text('the app'), findsNothing);
  });

  testWidgets('a build without settings says so', (tester) async {
    await show(
      tester,
      const RelayFirebaseConfig(
        apiKey: '',
        databaseUrl: '',
        syncUid: '',
        serverClientId: '',
      ),
    );
    expect(find.text('Unconfigured'), findsOneWidget);
    expect(find.text('the app'), findsNothing);
  });

  testWidgets('holds WCAG 2.2 AAA', (tester) async {
    for (final id in ['', 'id']) {
      await tester.pumpWidget(const SizedBox());
      await show(
        tester,
        RelayFirebaseConfig(
          apiKey: id,
          databaseUrl: id.isEmpty ? '' : 'https://fake',
          syncUid: id,
          serverClientId: id,
        ),
      );
      await expectWcagAaa(tester);
    }
  });
}

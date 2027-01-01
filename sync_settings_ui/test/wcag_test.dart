import 'package:crdt_sync/crdt_sync.dart';
import 'package:design_system/design_system.dart';
import 'package:design_system/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sync_settings_ui/sync_settings_ui.dart';

void main() {
  for (final signedIn in [false, true]) {
    testWidgets('holds WCAG 2.2 AAA, signed in: $signedIn', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildLightTheme(),
          darkTheme: buildDarkTheme(),
          home: SyncSettingsScreen(
            accountLoader: () async => signedIn
                ? const FirebaseAccount(email: 'a@b.com', password: 'x')
                : null,
            accountSaver: (_) async {},
            accountClearer: () async {},
            sessionProbe: () async => signedIn,
            firebaseFactory: () async => null,
            googleFirebaseFactory: () async => null,
            googleAvailable: true,
            backup: BackupSlot(
              label: 'notes',
              export: () async => throw const BackupCancelled(),
              import: () async => throw const BackupCancelled(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await expectWcagAaa(tester);
      final password = find.byType(ExpansionTile);
      if (password.evaluate().isEmpty) return;
      await tester.ensureVisible(password);
      await tester.tap(password);
      await tester.pumpAndSettle();
      await expectWcagAaa(tester);
    });
  }
}

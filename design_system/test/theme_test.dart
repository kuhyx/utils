import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('buildDarkTheme', () {
    final theme = buildDarkTheme();

    test('uses the frozen dark palette', () {
      final scheme = theme.colorScheme;
      expect(scheme.brightness, Brightness.dark);
      expect(scheme.surface, AppPalette.ink);
      expect(scheme.surfaceContainerHigh, AppPalette.inkRaised1);
      expect(scheme.surfaceContainerHighest, AppPalette.inkRaised2);
      expect(scheme.onSurface, AppPalette.textOnDark);
      expect(scheme.onSurfaceVariant, AppPalette.mutedOnDark);
      expect(scheme.outline, AppPalette.controlLineDark);
      expect(scheme.error, AppPalette.danger);
    });

    test('scaffold background matches the surface', () {
      expect(theme.scaffoldBackgroundColor, theme.colorScheme.surface);
    });
  });

  group('buildLightTheme', () {
    final theme = buildLightTheme();

    test('uses the frozen light palette', () {
      final scheme = theme.colorScheme;
      expect(scheme.brightness, Brightness.light);
      expect(scheme.surface, AppPalette.paper);
      expect(scheme.surfaceContainerHighest, AppPalette.paperRaised);
      expect(scheme.onSurface, AppPalette.textOnLight);
      expect(scheme.onSurfaceVariant, AppPalette.mutedOnLight);
      expect(scheme.outline, AppPalette.controlLineLight);
      expect(scheme.error, AppPalette.dangerOnLight);
    });

    test('scaffold background matches the surface', () {
      expect(theme.scaffoldBackgroundColor, theme.colorScheme.surface);
    });
  });

  for (final entry in {
    'dark': buildDarkTheme(),
    'light': buildLightTheme(),
  }.entries) {
    group('${entry.key} theme', () {
      final dark = entry.value.colorScheme.brightness == Brightness.dark;
      final accent = dark ? AppPalette.accent : AppPalette.accentTextOnLight;
      final onFill = dark ? AppPalette.onFill : AppPalette.onFillLight;

      final theme = entry.value;

      test('is Material 3', () {
        expect(theme.useMaterial3, isTrue);
      });

      test('has one accent: secondary and tertiary mirror primary', () {
        final scheme = theme.colorScheme;
        expect(scheme.primary, accent);
        expect(scheme.secondary, accent);
        expect(scheme.tertiary, accent);
      });

      test('draws dark text on every filled surface', () {
        final scheme = theme.colorScheme;
        expect(scheme.onPrimary, onFill);
        expect(scheme.onSecondary, onFill);
        expect(scheme.onTertiary, onFill);
        expect(scheme.onError, onFill);
      });

      test('never leaks stock Material teal into container slots', () {
        final scheme = theme.colorScheme;
        expect(scheme.onSecondaryContainer, onFill);
        expect(scheme.onTertiaryContainer, onFill);
        expect(scheme.secondaryContainer, accent);
        expect(scheme.tertiaryContainer, accent);
      });

      test('registers the status colors as a theme extension', () {
        final status = theme.extension<AppStatusColors>();
        expect(status, isNotNull);
        expect(
          status!.success,
          dark ? AppPalette.success : AppPalette.successOnLight,
        );
      });

      test('sizes text from the shared type scale', () {
        final text = theme.textTheme;
        expect(text.bodyLarge?.fontSize, AppTextSize.body);
        expect(text.bodyMedium?.fontSize, AppTextSize.body);
        expect(text.titleLarge?.fontSize, AppTextSize.title);
        expect(text.titleMedium?.fontSize, AppTextSize.subtitle);
        expect(text.labelMedium?.fontSize, AppTextSize.label);
        expect(text.labelSmall?.fontSize, AppTextSize.caption);
      });

      test('inputs are filled, rounded, and show a 2px accent focus ring', () {
        final input = theme.inputDecorationTheme;
        expect(input.filled, isTrue);
        expect(input.fillColor, theme.colorScheme.surfaceContainerHighest);

        final focused = input.focusedBorder! as OutlineInputBorder;
        expect(focused.borderSide.color, accent);
        expect(focused.borderSide.width, 2.0);
        expect(focused.borderRadius, BorderRadius.circular(AppRadius.sm));

        for (final border in [input.border!, input.enabledBorder!]) {
          expect(
            (border as OutlineInputBorder).borderSide.color,
            theme.colorScheme.outline,
          );
        }
        expect(input.labelStyle?.color, theme.colorScheme.onSurfaceVariant);
      });

      test('dividers use the quiet line at 1px', () {
        expect(theme.dividerTheme.color, theme.colorScheme.outlineVariant);
        expect(theme.dividerTheme.thickness, 1.0);
        expect(theme.dividerTheme.space, AppSpacing.md);
      });
    });
  }

  testWidgets('a calendar and a clock look like every other dialog', (
    tester,
  ) async {
    for (final theme in [buildDarkTheme(), buildLightTheme()]) {
      Future<Material> surface(Widget dialog) async {
        await tester.pumpWidget(MaterialApp(theme: theme, home: dialog));
        await tester.pumpAndSettle();
        return tester.widget<Material>(
          find
              .descendant(
                of: find.byType(Dialog),
                matching: find.byType(Material),
              )
              .first,
        );
      }

      final plain = await surface(const AlertDialog(title: Text('Plain')));
      for (final picker in [
        DatePickerDialog(
          firstDate: DateTime(2026),
          lastDate: DateTime(2028),
          initialDate: DateTime(2027),
        ),
        const TimePickerDialog(initialTime: TimeOfDay(hour: 7, minute: 30)),
      ]) {
        final drawn = await surface(picker);
        expect(drawn.shape, plain.shape);
        expect(drawn.elevation, plain.elevation);
        expect(drawn.color, plain.color);
      }
    }
  });
}

// The themes hold WCAG 2.2 level AAA by measurement, not by a pinned hex: a new
// shade that fails a ratio fails here, whatever the token table says.
import 'dart:math' as math;

import 'package:design_system/design_system.dart';
import 'package:design_system/src/focus_ring.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

double _ratio(Color a, Color b) {
  final one = a.computeLuminance();
  final two = b.computeLuminance();
  return (math.max(one, two) + 0.05) / (math.min(one, two) + 0.05);
}

/// 1.4.6 Contrast (Enhanced): text below 24 px.
const double _text = 7;

/// 1.4.11 Non-text Contrast: the edge of a control, the focus ring.
const double _edge = 3;

void main() {
  for (final (name, theme) in [
    ('light', buildLightTheme()),
    ('dark', buildDarkTheme()),
  ]) {
    final scheme = theme.colorScheme;
    final status = theme.extension<AppStatusColors>()!;
    final surfaces = {
      'surface': scheme.surface,
      'surfaceContainerLow': scheme.surfaceContainerLow,
      'surfaceContainer': scheme.surfaceContainer,
      'surfaceContainerHigh': scheme.surfaceContainerHigh,
      'surfaceContainerHighest': scheme.surfaceContainerHighest,
    };
    final roles = {
      'primary': (scheme.primary, scheme.onPrimary),
      'secondary': (scheme.secondary, scheme.onSecondary),
      'tertiary': (scheme.tertiary, scheme.onTertiary),
      'error': (scheme.error, scheme.onError),
      'success': (status.success, status.onStatus),
      'warning': (status.warning, status.onStatus),
      'danger': (status.danger, status.onStatus),
      'info': (status.info, status.onStatus),
    };

    group('$name theme, WCAG 2.2 AAA', () {
      for (final MapEntry(key: where, value: surface) in surfaces.entries) {
        test('text is 7:1 on $where', () {
          expect(_ratio(scheme.onSurface, surface), greaterThan(_text));
          expect(_ratio(scheme.onSurfaceVariant, surface), greaterThan(_text));
        });

        test('each role is 7:1 as text on $where', () {
          for (final MapEntry(key: role, value: (color, _)) in roles.entries) {
            expect(_ratio(color, surface), greaterThan(_text), reason: role);
          }
        });

        test('the edge of a control is 3:1 on $where', () {
          expect(_ratio(scheme.outline, surface), greaterThan(_edge));
        });
      }

      test('each role is 7:1 as a fill under its label', () {
        for (final MapEntry(key: role, value: (color, on)) in roles.entries) {
          expect(_ratio(color, on), greaterThan(_text), reason: role);
        }
      });

      test('the focus ring is 2 px and 3:1 against the page', () {
        final ring = focusRingSide(scheme);
        expect(ring.width, greaterThanOrEqualTo(2));
        expect(_ratio(ring.color, scheme.surface), greaterThan(_edge));
      });

      test('a button in a tone is 7:1 under its label', () {
        for (final tone in AppButtonTone.values) {
          // A fill that lets a photo through is judged on the worst one: white.
          final fill = Color.alphaBlend(tone.fill, Colors.white);
          expect(
            _ratio(fill, tone.onFill),
            greaterThan(_text),
            reason: tone.name,
          );
        }
      });
    });
  }
}

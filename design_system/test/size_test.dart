@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Each widget of the library. kuhy, 2027-01-02: "after wcag changes I do not
/// want to have MORE components AND variants". A new need is met by a part that
/// is here. A name may only go away from this list.
const _widgets = {
  'AppBubble', 'AppButton', 'AppCard', 'AppDayCell', 'AppDemoView', //
  'AppDot', 'AppMenuField', 'AppPage', 'AppPageDots', 'AppPanel', 'AppPhoto',
  'AppPhotoViewer', 'AppPill', 'AppPin', 'AppPlaces', 'AppProgress',
  'AppQuote', 'AppTap', 'AppTip', 'AppWell', 'ClearFocus', 'EmptyState',
  'FitGrid', 'FocusRingBox', 'KLogo', 'KLogoLarge', 'KLogoMedium',
  'KLogoSmall', 'KLogoXLarge', 'SectionHeader',
};

void main() {
  final code = [
    for (final file in Directory('lib/src').listSync(recursive: true))
      if (file is File && file.path.endsWith('.dart')) file.readAsStringSync(),
  ].join('\n');

  test('the library has no widget that was not there', () {
    final now = {
      for (final found in RegExp(
        r'^class ([A-Z]\w*)(?:<[^{]*>)?\s+extends\s+State(?:less|ful)Widget',
        multiLine: true,
      ).allMatches(code))
        found[1]!,
    };
    expect(now, contains('AppButton'));
    expect(now.difference(_widgets), isEmpty);
  });

  test('a button has no tone of its own', () {
    expect(code, isNot(contains('AppButtonTone')));
    expect(code, isNot(matches(RegExp(r'\bonImage\b'))));
  });
}

/// One call that measures a pumped page against WCAG 2.2 level AAA.
library;

import 'dart:ui' show Tristate;

import 'package:design_system/src/testing/wcag_contrast.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 2.5.5 Target Size (Enhanced), less the targets in [equivalent]: those with
/// another control of full size on the page that does the same.
// ignore: invalid_use_of_visible_for_testing_member, this library is for tests
class _Target extends MinimumTapTargetGuideline {
  const _Target(this.equivalent)
    : super(
        size: const Size(44, 44),
        link: 'https://www.w3.org/TR/WCAG22/#target-size-enhanced',
      );

  final Set<int> equivalent;

  @override
  bool shouldSkipNode(SemanticsNode node) =>
      equivalent.contains(node.id) || super.shouldSkipNode(node);
}

/// Fails when the page that [tester] shows breaks WCAG 2.2 level AAA. Pump the
/// page first, then call this once for each state worth a look (a list, an
/// open dialog, an error).
///
/// It looks at the page in the light and the dark theme, and measures: text at
/// 7:1 and icons at 3:1, targets of 44 px, a spoken name on each of them, each
/// of them reachable by keyboard, and nothing cut off at twice the text size
/// or in a window 320 px wide.
///
/// [except] are parts that a rule does not bind, each with the reason: a logo,
/// a photo. [reflow] is false only for a page that needs two dimensions to be
/// understood: a map, a wide table.
Future<void> expectWcagAaa(
  WidgetTester tester, {
  Map<Finder, String> except = const {},
  bool reflow = true,
}) async {
  for (final reason in except.values) {
    expect(reason.trim(), isNotEmpty, reason: 'say why a part is exempt');
  }
  final semantics = tester.ensureSemantics();
  final platform = tester.platformDispatcher;
  // What the test itself asked for comes back at the end.
  final brightnessBefore = platform.platformBrightness;
  final scaleBefore = platform.textScaleFactor;
  final faults = <String>{};
  try {
    for (final brightness in Brightness.values) {
      platform.platformBrightnessTestValue = brightness;
      await _settle(tester);
      final found = [
        ...await contrastFaults(tester, skip: except.keys),
        ..._unreachable(tester),
        for (final guideline in [_Target(_days()), labeledTapTargetGuideline])
          ?await _reasonOf(guideline, tester),
      ];
      faults.addAll([for (final fault in found) '${brightness.name}: $fault']);
    }
    platform.platformBrightnessTestValue = brightnessBefore;
    faults.addAll(await _cutOff(tester, reflow: reflow));
  } finally {
    platform
      ..platformBrightnessTestValue = brightnessBefore
      ..textScaleFactorTestValue = scaleBefore;
    semantics.dispose();
  }
  await _settle(tester);
  expect(faults, isEmpty, reason: 'WCAG 2.2 AAA:\n${faults.join('\n')}');
}

Future<void> _settle(WidgetTester tester) async {
  // A button starts its own change of colour when that of the theme has ended,
  // so one long frame is not enough. pumpAndSettle would wait for a spinner.
  for (var frame = 0; frame < 4; frame++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

Future<String?> _reasonOf(
  AccessibilityGuideline guideline,
  WidgetTester tester,
) async {
  final result = await guideline.evaluate(tester);
  return result.passed ? null : result.reason;
}

/// 2.1.3 Keyboard (No Exception): what a tap does, a key must do too.
List<String> _unreachable(WidgetTester tester) {
  final faults = <String>[];
  final handles = _sheetHandles(tester);
  void visit(SemanticsNode node) {
    node.visitChildren((child) {
      visit(child);
      return true;
    });
    final data = node.getSemanticsData();
    final flags = data.flagsCollection;
    if (node.isMergedIntoParent ||
        node.isInvisible ||
        flags.isHidden ||
        flags.isFocused != Tristate.none ||
        flags.isEnabled == Tristate.isFalse ||
        !data.hasAction(SemanticsAction.tap) ||
        // The dimmed page behind a dialog: Escape does the same.
        data.hasAction(SemanticsAction.dismiss) ||
        handles.contains(node.id)) {
      return;
    }
    faults.add(
      '"${data.label}" can be tapped but the keyboard cannot reach it',
    );
  }

  for (final view in tester.binding.renderViews) {
    visit(view.owner!.semanticsOwner!.rootSemanticsNode!);
  }
  return faults;
}

/// The days of Material's date picker, which are as low as its window makes
/// them, when its button to type the date instead is there.
Set<int> _days() {
  final days = <int>{};
  for (final day in find.byElementPredicate((element) {
    return '${element.widget.runtimeType}' == '_Day';
  }).evaluate()) {
    final mode = day
        .findAncestorWidgetOfExactType<DatePickerDialog>()
        ?.initialEntryMode;
    if (mode != DatePickerEntryMode.calendar &&
        mode != DatePickerEntryMode.input) {
      continue;
    }
    // The grid around the days may own the node, so look up from the day.
    RenderObject? part = day.renderObject;
    while (part != null && part.debugSemantics == null) {
      part = part.parent;
    }
    // A day of a seventh of the window has a size that floats round.
    if (part?.debugSemantics case final node?
        when (node.rect.width - day.size!.width).abs() < 0.01 &&
            (node.rect.height - day.size!.height).abs() < 0.01) {
      days.add(node.id);
    }
  }
  return days;
}

/// The drag handle of each sheet that Escape closes: a tap on it does the same.
///
/// The handle is private to Material, so its name is all there is to find it.
Set<int> _sheetHandles(WidgetTester tester) => {
  for (final handle in find.byElementPredicate((element) {
    return '${element.widget.runtimeType}' == '_DragHandle' &&
        (ModalRoute.of(element)?.barrierDismissible ?? false);
  }).evaluate())
    ?find
        .descendant(
          of: find.byElementPredicate((element) => element == handle),
          matching: find.byType(Semantics),
        )
        .evaluate()
        .first
        .renderObject
        ?.debugSemantics
        ?.id,
};

/// 1.4.4 Resize Text and 1.4.10 Reflow: an overflow is content cut off.
Future<List<String>> _cutOff(
  WidgetTester tester, {
  required bool reflow,
}) async {
  final faults = <String>[];
  var state = '';
  final old = FlutterError.onError;
  FlutterError.onError = (details) {
    final text = details.exceptionAsString();
    if (text.contains('overflowed')) {
      faults.add('$state: ${text.split('\n').first}');
    } else {
      old?.call(details);
    }
  };
  final view = tester.view;
  final size = view.physicalSize;
  try {
    state = 'text at 200%';
    final platform = tester.platformDispatcher;
    final scale = platform.textScaleFactor;
    platform.textScaleFactorTestValue = 2;
    await _settle(tester);
    platform.textScaleFactorTestValue = scale;
    if (reflow) {
      state = 'a window 320 px wide';
      view.physicalSize = Size(320 * view.devicePixelRatio, size.height);
      await _settle(tester);
    }
  } finally {
    view.physicalSize = size;
    await _settle(tester);
    FlutterError.onError = old;
  }
  return faults;
}

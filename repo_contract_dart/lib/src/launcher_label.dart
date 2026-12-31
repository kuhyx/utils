import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/android_manifest.dart';
import 'package:repo_contract/src/gradle_blocks.dart';
import 'package:repo_contract/src/label_widths.dart';
import 'package:repo_contract/src/xml_tree.dart';
import 'package:xml/xml.dart';

const int _maxLength = 10;
const String _strings = 'android/app/src/main/res/values/strings.xml';
final RegExp _letters = RegExp(r'^[A-Za-z]+$');
final RegExp _words = RegExp(r'^[A-Za-z]+( [A-Za-z]+)*$');
final RegExp _capital = RegExp(r'^\p{Uppercase}', unicode: true);
final RegExp _stringRef = RegExp(
  '^@string/([$pythonWordClass]+)\$',
  unicode: true,
);
final RegExp _placeholder = RegExp(
  '^\\\$\\{([$pythonWordClass]+)\\}\$',
  unicode: true,
);
const String _unresolved = 'cannot resolve the launcher name';

/// Every rule for a launcher name that [name] breaks (kuhy, 2026-10-23).
///
/// A name starts with a capital, has only ASCII letters and at most 10 of them,
/// so the Pixel launcher never cuts it; its width has a limit too (FocusOwner,
/// 10 letters, was still cut). The same rules are in testsAndMisc
/// `python_pkg/app_icons/labels.py`. With [words], the `Name=` of a desktop
/// entry: a menu shows "Sick days", so one space between words is fine there.
List<String> labelProblems(String name, {bool words = false}) {
  if (name.isEmpty) return ['label is empty'];
  final said = pythonReprOf(name);
  final valid = (words ? _words : _letters).hasMatch(name);
  final width = valid ? labelWidth(name.replaceAll(' ', '')) : 0;
  final length = name.runes.length;
  final rule = words
      ? 'must be ASCII letters, one space between words (no _ or symbols)'
      : 'must contain only ASCII letters (no spaces, _ or symbols)';
  final wide =
      '$said is $width wide in the launcher font; at most $maxLabelWidth fit';
  return [
    if (!valid) '$said $rule',
    if (!_capital.hasMatch(name)) '$said must start with a capital letter',
    if (width > maxLabelWidth) wide,
    if (length > _maxLength)
      '$said has $length characters; at most $_maxLength fit',
  ];
}

List<String> _ofString(PythonPath app, String attribute, String name) {
  try {
    for (final node in parseXml(app, _strings).iter('string')) {
      if (node.getAttribute('name') == name) {
        return [
          for (final problem in labelProblems(node.innerText))
            '$attribute = $problem',
        ];
      }
    }
  } on ManifestError {
    return ['$attribute: $_strings is missing or unreadable; $_unresolved'];
  }
  return ['$attribute: no <string name="$name"> in $_strings; $_unresolved'];
}

List<String> _ofPlaceholder(PythonPath app, String attribute, String key) {
  final (rel, gradle) = gradleScript(app);
  if (rel == null) {
    return ['$attribute: no android/app/build.gradle(.kts); $_unresolved'];
  }
  final values = placeholderValues(gradle, key, unsuffixedOnly: true);
  if (values.isEmpty) {
    final scope = placeholderValues(gradle, key).isEmpty
        ? ''
        : ' for an unsuffixed variant';
    final none = 'no manifestPlaceholders["$key"] assignment$scope in $rel';
    return ['$attribute: $none; $_unresolved'];
  }
  return [
    for (final (where, value) in values)
      if (value == null)
        '$attribute: the value set in $where is not a string literal;'
            ' $_unresolved'
      else
        for (final problem in labelProblems(value))
          '$attribute in $where = $problem',
  ];
}

/// The problems with one `android:label`; [attribute] starts each of them.
List<String> _resolve(PythonPath app, String attribute, String label) {
  if (_stringRef.firstMatch(label) case final match?) {
    return _ofString(app, '$attribute $label', match[1]!);
  }
  if (_placeholder.firstMatch(label) case final match?) {
    return _ofPlaceholder(app, '$attribute $label', match[1]!);
  }
  if (label.startsWith('@') || label.contains(r'${')) {
    const ways = r'use a literal, @string/<name> or ${<placeholder>}';
    final said = '$attribute ${pythonReprOf(label)}';
    return ['$said cannot be resolved statically: $ways'];
  }
  return [for (final problem in labelProblems(label)) '$attribute $problem'];
}

/// Rule 1, for one Flutter app: the name that the phone shows.
///
/// That is `android:label` of the application, and of each activity with MAIN
/// and LAUNCHER, which goes before it. A name is a literal, a `@string/<name>`
/// or a `${placeholder}` of gradle outside the variants that rule 3 hides. What
/// cannot be read is a problem, never a silent pass.
List<String> appLabelProblems(PythonPath app) {
  try {
    final root = parseXml(app, mainManifest);
    final application = root.childElements
        .where((element) => element.isTag('application'))
        .firstOrNull;
    final label = application?.android('label');
    if (label == null) {
      return [
        '$mainManifest: <application> has no android:label; $_unresolved',
      ];
    }
    return [
      ..._resolve(app, 'android:label', label),
      for (final activity in mainLaunchers(root))
        if (activity.android('label') case final own?)
          ..._resolve(
            app,
            '<activity ${activity.android('name') ?? '?'}> android:label',
            own,
          ),
    ];
  } on ManifestError catch (error) {
    return ['${error.message}; $_unresolved'];
  }
}

import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/files.dart';
import 'package:repo_contract/src/gradle_blocks.dart';
import 'package:repo_contract/src/xml_tree.dart';
import 'package:xml/xml.dart';

const String _launcher = 'android.intent.category.LAUNCHER';
const String _mainAction = 'android.intent.action.MAIN';

/// The manifest that every Android app has.
const String mainManifest = 'android/app/src/main/AndroidManifest.xml';
const List<String> _scripts = [
  'android/app/build.gradle.kts', 'android/app/build.gradle', //
];

/// The build script of the app module and its text; null and empty without one.
(String?, String) gradleScript(PythonPath app) {
  for (final name in _scripts) {
    if (isFile(app / name)) return (name, readText(app / name));
  }
  return (null, '');
}

/// Activities, then aliases.
List<XmlElement> _activities(XmlElement root) => [
  ...root.iter('activity'),
  ...root.iter('activity-alias'),
];

/// Each filter of [activity] that has LAUNCHER, with that category.
List<(XmlElement, XmlElement)> _launchers(XmlElement activity) => [
  for (final filter in activity.iter('intent-filter'))
    for (final category in filter.iter('category'))
      if (category.android('name') == _launcher) (filter, category),
];

Iterable<XmlElement> _mainActions(XmlElement filter) => filter
    .iter('action')
    .where((action) => action.android('name') == _mainAction);

/// The activities with a filter that has both MAIN and LAUNCHER.
List<XmlElement> mainLaunchers(XmlElement root) => [
  for (final activity in _activities(root))
    if (_launchers(activity).any((pair) => _mainActions(pair.$1).isNotEmpty))
      activity,
];

bool _isRemoved(XmlElement element) =>
    const {'remove', 'removeAll'}.contains(element.tools('node'));

/// Whether [activity], its MAIN filter or MAIN itself is removed.
bool _removesMain(XmlElement activity) =>
    _isRemoved(activity) ||
    activity
        .iter('intent-filter')
        .any(
          (filter) => _mainActions(
            filter,
          ).any((action) => _isRemoved(filter) || _isRemoved(action)),
        );

String _short(String name) => name.split('.').last;

/// How the manifest [root] of a variant fails to hide the activity [name].
String? _hideProblem(XmlElement root, String name, String rel, String variant) {
  final own = _activities(
    root,
  ).where((act) => _short(act.android('name') ?? '') == _short(name)).toList();
  if (own.any(_removesMain)) {
    return "variant '$variant': $rel removes $_mainAction from $name;"
        ' keep MAIN so `am start -n` still works';
  }
  final hidden = own
      .expand(_launchers)
      .any((pair) => pair.$2.tools('node') == 'remove');
  return hidden
      ? null
      : "variant '$variant': $rel does not remove the LAUNCHER category from"
            ' $name (tools:node="remove" on the <category>)';
}

/// Rule 3, for one Flutter app: a variant with its own applicationIdSuffix
/// installs beside the real app, so it may not put a second icon in the
/// launcher.
///
/// Its manifest removes the LAUNCHER category and keeps MAIN, so that
/// `adb shell am start -n` still opens it:
///
///     <activity android:name=".MainActivity">
///         <intent-filter>
///             <action android:name="android.intent.action.MAIN"/>
///             <category android:name="android.intent.category.LAUNCHER"
///                       tools:node="remove"/>
///         </intent-filter>
///     </activity>
List<String> variantProblems(PythonPath app) {
  final variants = suffixedVariants(gradleScript(app).$2);
  final List<String> names;
  try {
    names = [
      for (final activity in _activities(parseXml(app, mainManifest)))
        if (_launchers(activity).isNotEmpty) activity.android('name') ?? '',
    ];
  } on ManifestError {
    return []; // Rule 1 reports the main manifest.
  }
  if (names.isEmpty) return [];
  final out = <String>[];
  for (final variant in variants) {
    final rel = PythonPath('android/app/src') / variant / 'AndroidManifest.xml';
    if (!isFile(app / rel.text)) {
      out.add(
        "variant '$variant' sets applicationIdSuffix but ${rel.text} is "
        'missing: hide it with <category android:name="$_launcher"'
        ' tools:node="remove"/> in ${names.first}\'s intent-filter',
      );
      continue;
    }
    try {
      final root = parseXml(app, rel.text);
      out.addAll([
        for (final name in names) ?_hideProblem(root, name, rel.text, variant),
      ]);
    } on ManifestError catch (error) {
      out.add(error.message);
    }
  }
  return out;
}

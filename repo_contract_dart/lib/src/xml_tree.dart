import 'package:python_compat/python_compat.dart';
import 'package:repo_contract/src/files.dart';
import 'package:repo_contract/src/xml_strict.dart';
import 'package:xml/xml.dart';

const String _android = 'http://schemas.android.com/apk/res/android';
const String _tools = 'http://schemas.android.com/tools';

/// A file is missing or not valid XML; [message] is the full reason.
class ManifestError extends FormatException {
  /// Creates the error.
  const ManifestError(super.message);
}

/// The root element of the file [rel] of [app].
XmlElement parseXml(PythonPath app, String rel) {
  final text = readText(app / rel);
  if (text.isEmpty) throw ManifestError('$rel is missing or unreadable');
  if (firstXmlError(text) case final at?) {
    final line = '\n'.allMatches(text.substring(0, at)).length + 1;
    throw ManifestError('$rel is not valid XML: not well-formed, line $line');
  }
  try {
    final root = XmlDocument.parse(text).rootElement;
    _checkNames(root);
    return root;
  } on XmlException catch (error) {
    throw ManifestError('$rel is not valid XML: ${error.message}');
  }
}

/// Python refuses a prefix that no `xmlns:` declares and an attribute that is
/// there twice; the package takes both.
void _checkNames(XmlElement root) {
  for (final element in [root, ...root.descendantElements]) {
    final seen = <String>{};
    for (final name in [
      element.name,
      for (final attribute in element.attributes) attribute.name,
    ]) {
      final prefix = name.prefix;
      if (prefix != null &&
          prefix != 'xmlns' &&
          prefix != 'xml' &&
          name.namespaceUri == null) {
        throw XmlTagException('unbound prefix: ${name.qualified}');
      }
    }
    for (final attribute in element.attributes) {
      if (!seen.add(attribute.name.qualified)) {
        throw XmlTagException('duplicate attribute: ${attribute.name}');
      }
    }
  }
}

/// How the gate reads elements, as `xml.etree` does.
extension XmlTree on XmlElement {
  /// Itself and what is under it, if it is a [tag] without a namespace.
  Iterable<XmlElement> iter(String tag) =>
      [this, ...descendantElements].where((element) => element.isTag(tag));

  /// Whether it is a [tag] without a namespace.
  bool isTag(String tag) => name.qualified == tag && name.namespaceUri == null;

  /// The value of `android:[key]`.
  String? android(String key) => getAttribute(key, namespaceUri: _android);

  /// The value of `tools:[key]`.
  String? tools(String key) => getAttribute(key, namespaceUri: _tools);
}

import 'package:xml/xml.dart';

/// The dark colour of the palette.
const String ink = '#211D1B';

/// The gold of the palette.
const String accent = '#B8862E';

final RegExp _ink = RegExp(ink, caseSensitive: false);
final RegExp _accent = RegExp(accent, caseSensitive: false);

/// A drawing that the XML reader takes, but the rules of XML do not.
class NotXml implements Exception {
  /// With the reason.
  const NotXml(this.message);

  /// Why.
  final String message;
}

/// Reads [svg]; throws a [NotXml].
XmlElement rootOfSvg(String svg) {
  final XmlElement root;
  try {
    final text = svg.startsWith('\ufeff') ? svg.substring(1) : svg;
    root = XmlDocument.parse(text).rootElement;
  } on XmlException catch (error) {
    throw NotXml(error.message);
  }
  // The reader lets these two pass; rsvg-convert and Python do not.
  for (final element in [root, ...root.descendantElements]) {
    final seen = <String>{};
    for (final XmlAttribute(:name) in element.attributes) {
      if (!seen.add(name.qualified)) {
        throw NotXml('<${element.name}> has $name twice');
      }
    }
    for (final name in [
      element.name,
      for (final attribute in element.attributes) attribute.name,
    ]) {
      final prefix = name.prefix;
      if (prefix == null || prefix == 'xmlns' || prefix == 'xml') continue;
      if (name.namespaceUri == null) {
        throw NotXml('nothing says what $prefix: is');
      }
    }
  }
  return root;
}

/// Ink and accent the other way round, so the field has the accent.
String inverted(String svg) => svg
    .replaceAll(_ink, '#__SWAP__')
    .replaceAll(_accent, ink)
    .replaceAll('#__SWAP__', accent);

/// No field, and every mark in ink.
String oneColour(String svg) {
  final root = rootOfSvg(svg);
  final fields = [
    for (final element in root.descendantElements)
      if (element.getAttribute('id') == 'field') element,
  ];
  for (final field in fields) {
    field.remove();
  }
  return root.toXmlString().replaceAll(_accent, ink);
}

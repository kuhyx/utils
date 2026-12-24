const _plain = {
  'a': 'ąáàâäãåā',
  'c': 'ćçč',
  'd': 'ďđ',
  'e': 'ęéèêëěē',
  'g': 'ğ',
  'i': 'íìîïīı',
  'l': 'łľĺ',
  'n': 'ńñň',
  'o': 'óòôöõőøō',
  'r': 'řŕ',
  's': 'śšşș',
  't': 'ťțţ',
  'u': 'úùûüůűū',
  'y': 'ýÿ',
  'z': 'źżž',
  'ae': 'æ',
  'oe': 'œ',
  'ss': 'ß',
};

final Map<String, String> _plainOf = {
  for (final MapEntry(key: plain, value: marked) in _plain.entries)
    for (final letter in marked.split('')) letter: plain,
};

final _marked = RegExp('[${_plain.values.join()}]');
final _combining = RegExp(r'\p{M}+', unicode: true);
final _gap = RegExp(r'[^\p{L}\p{N}]+', unicode: true);
final _asciiGap = RegExp('[^a-z0-9]+');
final _notAscii = RegExp(r'[^\x00-\x7f]');

/// [text] in lower case with no marks, and one space for anything but letters
/// and digits, so `sliwka` finds `Śliwka`.
String fold(String text) {
  final lower = text.toLowerCase();
  if (!_notAscii.hasMatch(lower)) {
    return lower.replaceAll(_asciiGap, ' ').trim();
  }
  return lower
      .replaceAllMapped(_marked, (match) => _plainOf[match[0]]!)
      .replaceAll(_combining, '')
      .replaceAll(_gap, ' ')
      .trim();
}

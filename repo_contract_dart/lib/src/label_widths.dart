/// Widths of the ASCII letters in the label font of the Pixel launcher.
///
/// Measured from `GoogleSansFlex-Regular.ttf` of kuhy's Pixel 6a, at 100px per
/// em, rounded. Only the numbers are here: the font may not be shared. Kerning
/// is left out; it moved no measured label by more than 1%. The same table is
/// in testsAndMisc `python_pkg/app_icons/_label_widths.py`: keep them equal.
const Map<String, int> _advance = {
  'a': 54, 'b': 60, 'c': 54, 'd': 60, 'e': 56, 'f': 38, 'g': 60, 'h': 56, //
  'i': 23, 'j': 23, 'k': 50, 'l': 21, 'm': 88, 'n': 56, 'o': 60, 'p': 60,
  'q': 60, 'r': 38, 's': 47, 't': 36, 'u': 56, 'v': 51, 'w': 78, 'x': 49,
  'y': 51, 'z': 48, 'A': 67, 'B': 61, 'C': 74, 'D': 70, 'E': 55, 'F': 53,
  'G': 79, 'H': 70, 'I': 24, 'J': 53, 'K': 63, 'L': 51, 'M': 87, 'N': 71,
  'O': 82, 'P': 58, 'Q': 82, 'R': 59, 'S': 55, 'T': 54, 'U': 65, 'V': 63,
  'W': 94, 'X': 64, 'Y': 60, 'Z': 57,
};

/// The widest label seen whole in the app drawer is WakeAlarm (522);
/// FocusOwner (580) lost its last letters there (kuhy, 2026-10-23).
const int maxLabelWidth = 522;

/// The width of [name], which must be ASCII letters only.
int labelWidth(String name) =>
    name.split('').fold(0, (sum, letter) => sum + _advance[letter]!);

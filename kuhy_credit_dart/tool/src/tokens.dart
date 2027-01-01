/// Page background and panel colours for one theme.
typedef Palette = ({
  String bg,
  String surface,
  String border,
  String text,
  String focus,
});

/// Both palettes plus the theme-free sizes, in px.
typedef Tokens = ({
  Palette dark,
  Palette light,
  int radius,
  int spaceSm,
  int spaceMd,
  int textBody,
});

final _root = RegExp(r'^:root\s*\{(.*?)^\}', dotAll: true, multiLine: true);
final _anyRoot = RegExp(r':root\s*\{(.*?)\}', dotAll: true);
final _light = RegExp(
  r'@media \(prefers-color-scheme: light\)\s*\{\s*:root\s*\{(.*?)\}',
  dotAll: true,
);
final _variable = RegExp(r'(--[a-z0-9-]+):\s*([^;]+);');
final _comment = RegExp(r'/\*.*?\*/', dotAll: true);

/// Reads the few design tokens of the panel out of tokens.css.
///
/// The web stack's tokens.css is a copy of unified-design-system that
/// palette_check keeps equal to the others, so this one file is enough.
Tokens parseTokens(String source) {
  final css = source.replaceAll(_comment, '');
  final root = _variables(_root.firstMatch(css) ?? _anyRoot.firstMatch(css));
  final light = {...root, ..._variables(_light.firstMatch(css))};
  return (
    dark: _palette(root),
    light: _palette(light),
    radius: _px(root, '--radius-md'),
    spaceSm: _px(root, '--space-2'),
    spaceMd: _px(root, '--space-3'),
    textBody: _px(root, '--text-body'),
  );
}

Map<String, String> _variables(RegExpMatch? block) => {
  if (block != null)
    for (final v in _variable.allMatches(block[1]!)) v[1]!: v[2]!.trim(),
};

String _get(Map<String, String> table, String name) =>
    table[name] ?? (throw FormatException('tokens.css has no $name'));

Palette _palette(Map<String, String> table) => (
  bg: _get(table, '--bg'),
  surface: _get(table, '--surface-1'),
  border: _get(table, '--border'),
  text: _get(table, '--text'),
  focus: _get(table, '--focus-ring'),
);

int _px(Map<String, String> table, String name) {
  final value = _get(table, name);
  return int.parse(
    value.endsWith('px') ? value.substring(0, value.length - 2) : value,
  );
}

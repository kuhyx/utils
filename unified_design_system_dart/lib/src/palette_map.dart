// ignore_for_file: lines_longer_than_80_chars, its rows are a table

/// The places that hold the colours: the prose, the web, Flutter and Tk.
const List<String> paletteStacks = ['md', 'css', 'dart', 'tk'];

/// A colour and its name in each of [paletteStacks]. Null means that it is not
/// there on purpose, and `why` says for which reason.
typedef PaletteToken = ({String canonical, List<String?> names, String why});

/// One row for each colour. A new token needs a row here and in the Python
/// twin; the check fails on a colour without one.
const List<PaletteToken> palette = [
  (canonical: 'ink', names: ['ink', '--bg', 'ink', 'bg'], why: ''),
  (
    canonical: 'ink-raised-1',
    names: ['ink-raised-1', '--surface-1', 'inkRaised1', 'field_bg'],
    why: '',
  ),
  (
    canonical: 'ink-raised-2',
    names: ['ink-raised-2', '--surface-2', 'inkRaised2', null],
    why: 'Tk gates use a single raised step (field_bg); no second elevation.',
  ),
  (
    canonical: 'line-dark',
    names: ['line-dark', '--border', 'lineDark', null],
    why: 'Tk gates draw no borders; elevation is a fill step.',
  ),
  (
    canonical: 'text-on-dark',
    names: ['text-on-dark', '--text', 'textOnDark', 'fg'],
    why: '',
  ),
  (
    canonical: 'muted-on-dark',
    names: ['muted-on-dark', '--text-muted', 'mutedOnDark', 'muted'],
    why: '',
  ),
  (
    canonical: 'paper',
    names: ['paper', '--bg@light', 'paper', null],
    why: 'Tk: locker surfaces are always dark; there is no light theme.',
  ),
  (
    canonical: 'paper-raised',
    names: ['paper-raised', '--surface-1@light', 'paperRaised', null],
    why: 'Tk: no light theme.',
  ),
  (
    canonical: 'paper-raised-2',
    names: ['paper-raised', '--surface-2@light', 'paperRaised', null],
    why: 'Light theme has one raised step; Tk has no light theme.',
  ),
  (
    canonical: 'line-light',
    names: ['line-light', '--border@light', 'lineLight', null],
    why: 'Tk: no light theme, and no borders.',
  ),
  (
    canonical: 'text-on-light',
    names: ['text-on-light', '--text@light', 'textOnLight', null],
    why: 'Tk: no light theme.',
  ),
  (
    canonical: 'muted-on-light',
    names: ['muted-on-light', '--text-muted@light', 'mutedOnLight', null],
    why: 'Tk: no light theme.',
  ),
  (
    canonical: 'control-line-dark',
    names: ['control-line-dark', '--border-control', 'controlLineDark', null],
    why: 'Tk gates draw no borders.',
  ),
  (
    canonical: 'control-line-light',
    names: ['control-line-light', '--border-control@light', 'controlLineLight', null],
    why: 'Tk: no light theme.',
  ),
  (
    canonical: 'accent-on-light',
    names: ['accent-on-light', '--accent@light', 'accentTextOnLight', null],
    why: 'Tk: no light theme.',
  ),
  (
    canonical: 'accent-text',
    names: ['accent-on-light', '--accent-text@light', 'accentTextOnLight', null],
    why: 'Tk: no light theme.',
  ),
  (
    canonical: 'accent-text-dark',
    names: ['accent', '--accent-text', 'accent', null],
    why: 'The old web name of the accent as text.',
  ),
  (
    canonical: 'info-on-light',
    names: ['accent-on-light', '--info@light', 'accentTextOnLight', null],
    why: 'Tk: no light theme.',
  ),
  (
    canonical: 'success-on-light',
    names: ['success-on-light', '--success@light', 'successOnLight', null],
    why: 'Tk: no light theme.',
  ),
  (
    canonical: 'warning-on-light',
    names: ['warning-on-light', '--warning@light', 'warningOnLight', null],
    why: 'Tk: no light theme.',
  ),
  (
    canonical: 'danger-on-light',
    names: ['danger-on-light', '--danger@light', 'dangerOnLight', null],
    why: 'Tk: no light theme.',
  ),
  (
    canonical: 'on-fill-light',
    names: ['on-fill-light', '--on-fill@light', 'onFillLight', null],
    why: 'Tk: no light theme.',
  ),
  (
    canonical: 'focus-ring-light',
    names: ['accent-on-light', '--focus-ring@light', 'accentTextOnLight', null],
    why: 'Tk: no light theme.',
  ),
  (
    canonical: 'accent',
    names: ['accent', '--accent', 'accent', 'accent'],
    why: '',
  ),
  (
    canonical: 'info',
    names: ['info', '--info', 'info', null],
    why: 'Tk: no informational role distinct from accent in the gates.',
  ),
  (
    canonical: 'success',
    names: ['success', '--success', 'success', 'success'],
    why: '',
  ),
  (
    canonical: 'warning',
    names: ['warning', '--warning', 'warning', 'warning'],
    why: '',
  ),
  (
    canonical: 'danger',
    names: ['danger', '--danger', 'danger', 'danger'],
    why: '',
  ),
  (
    canonical: 'on-fill',
    names: ['on-fill', '--on-fill', 'onFill', 'on_fill'],
    why: '',
  ),
  (
    canonical: 'focus-ring',
    names: ['focus-ring', '--focus-ring', null, 'focus_ring'],
    why: '',
  ),
  (
    canonical: 'on-scrim',
    names: [null, '--on-scrim', null, null],
    why: 'Web-only: no scrim/overlay surface in the Flutter or Tk layers.',
  ),
  (
    canonical: 'cat-1',
    names: ['cat-1', '--cat-1', null, null],
    why: 'Ramp shipped for web only; no chart/tag surface in Dart or Tk yet.',
  ),
  (
    canonical: 'cat-2',
    names: ['cat-2', '--cat-2', null, null],
    why: 'Ramp shipped for web only; no chart/tag surface in Dart or Tk yet.',
  ),
  (
    canonical: 'cat-3',
    names: ['cat-3', '--cat-3', null, null],
    why: 'Ramp shipped for web only; no chart/tag surface in Dart or Tk yet.',
  ),
  (
    canonical: 'cat-4',
    names: ['cat-4', '--cat-4', null, null],
    why: 'Ramp shipped for web only; no chart/tag surface in Dart or Tk yet.',
  ),
  (
    canonical: 'cat-5',
    names: ['cat-5', '--cat-5', null, null],
    why: 'Ramp shipped for web only; no chart/tag surface in Dart or Tk yet.',
  ),
  (
    canonical: 'cat-6',
    names: ['cat-6', '--cat-6', null, null],
    why: 'Ramp shipped for web only; no chart/tag surface in Dart or Tk yet.',
  ),
];

/// Names in a source that are no colours: `structural_check` reads them.
final RegExp notColour = RegExp(
  r'^--(radius|space|text|tracking|font|measure|shadow)-|^--(font-sans|font-mono|measure)$',
);

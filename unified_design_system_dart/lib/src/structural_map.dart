// ignore_for_file: lines_longer_than_80_chars, its rows are a table

/// The code that holds sizes, shadows and motion.
const List<String> structuralStacks = ['css', 'dart', 'tk'];

/// A token `kind.name` and its name in each of [structuralStacks]. Null means
/// that it is not there on purpose, and `why` says for which reason.
typedef StructuralToken = ({String canonical, List<String?> names, String why});

/// One row for each token that is not a colour.
const List<StructuralToken> structuralTokens = [
  (
    canonical: 'space.xs',
    names: ['--space-1', 'AppSpacing.xs', 'LockSpacing.xs'],
    why: '',
  ),
  (
    canonical: 'space.sm',
    names: ['--space-2', 'AppSpacing.sm', 'LockSpacing.sm'],
    why: '',
  ),
  (
    canonical: 'space.md',
    names: ['--space-3', 'AppSpacing.md', 'LockSpacing.md'],
    why: '',
  ),
  (
    canonical: 'space.lg',
    names: ['--space-4', 'AppSpacing.lg', 'LockSpacing.lg'],
    why: '',
  ),
  (
    canonical: 'space.xl',
    names: ['--space-5', 'AppSpacing.xl', 'LockSpacing.xl'],
    why: '',
  ),
  (
    canonical: 'space.xxl',
    names: ['--space-6', 'AppSpacing.xxl', 'LockSpacing.xxl'],
    why: '',
  ),
  (
    canonical: 'radius.sm',
    names: ['--radius-sm', 'AppRadius.sm', null],
    why: 'Tk has no corner-radius primitive: widgets are square.',
  ),
  (
    canonical: 'radius.md',
    names: ['--radius-md', 'AppRadius.md', null],
    why: 'Tk has no corner-radius primitive: widgets are square.',
  ),
  (
    canonical: 'radius.lg',
    names: ['--radius-lg', 'AppRadius.lg', null],
    why: 'Tk has no corner-radius primitive: widgets are square.',
  ),
  (
    canonical: 'text.display',
    names: ['--text-display', 'AppTextSize.display', 'LockTypography.display'],
    why: '',
  ),
  (
    canonical: 'text.title',
    names: ['--text-title', 'AppTextSize.title', 'LockTypography.title'],
    why: '',
  ),
  (
    canonical: 'text.subtitle',
    names: [
      '--text-subtitle',
      'AppTextSize.subtitle',
      'LockTypography.subtitle',
    ],
    why: '',
  ),
  (
    canonical: 'text.body',
    names: ['--text-body', 'AppTextSize.body', 'LockTypography.body'],
    why: '',
  ),
  (
    canonical: 'text.label',
    names: ['--text-label', 'AppTextSize.label', 'LockTypography.label'],
    why: '',
  ),
  (
    canonical: 'text.caption',
    names: ['--text-caption', 'AppTextSize.caption', 'LockTypography.caption'],
    why: '',
  ),
  (
    canonical: 'shadow.1',
    names: ['--shadow-1', null, null],
    why:
        'Dark-first Flutter/Tk surfaces take no shadow (elevation is a fill step); only web light surfaces opt in.',
  ),
  (
    canonical: 'shadow.2',
    names: ['--shadow-2', null, null],
    why:
        'Dark-first Flutter/Tk surfaces take no shadow (elevation is a fill step); only web light surfaces opt in.',
  ),
  (
    canonical: 'duration.instant',
    names: ['--duration-instant', 'AppDuration.instant', null],
    why: 'Tkinter has no animation framework; a duration would be dead.',
  ),
  (
    canonical: 'duration.fast',
    names: ['--duration-fast', 'AppDuration.fast', null],
    why: 'Tkinter has no animation framework; a duration would be dead.',
  ),
  (
    canonical: 'duration.base',
    names: ['--duration-base', 'AppDuration.base', null],
    why: 'Tkinter has no animation framework; a duration would be dead.',
  ),
  (
    canonical: 'duration.slow',
    names: ['--duration-slow', 'AppDuration.slow', null],
    why: 'Tkinter has no animation framework; a duration would be dead.',
  ),
  (
    canonical: 'ease.standard',
    names: ['--ease-standard', 'AppCurve.standard', null],
    why: 'Tkinter has no animation framework; a duration would be dead.',
  ),
  (
    canonical: 'ease.decelerate',
    names: ['--ease-decelerate', 'AppCurve.decelerate', null],
    why: 'Tkinter has no animation framework; a duration would be dead.',
  ),
  (
    canonical: 'ease.accelerate',
    names: ['--ease-accelerate', 'AppCurve.accelerate', null],
    why: 'Tkinter has no animation framework; a duration would be dead.',
  ),
];

/// Names that no row compares, by stack, each with its reason.
const Map<String, Map<String, String>> exempt = {
  'css': {
    '--tracking-display':
        "Tracking is an approximate range in the freeze ('tight, e.g. -0.2px'), not a value.",
    '--tracking-title':
        "Tracking is an approximate range in the freeze ('tight, e.g. -0.2px'), not a value.",
    '--tracking-label':
        "Tracking is an approximate range in the freeze ('tight, e.g. -0.2px'), not a value.",
    '--tracking-caption':
        "Tracking is an approximate range in the freeze ('tight, e.g. -0.2px'), not a value.",
    '--font-sans':
        'Font stacks are per-platform by design (DOCS-tokens.md, Typography).',
    '--font-mono':
        'Font stacks are per-platform by design (DOCS-tokens.md, Typography).',
    '--measure':
        'Web-only prose line-length cap (rule 21); no Dart/Tk text measure.',
  },
  'dart': {},
  'tk': {
    'LockSpacing.focus_thickness':
        'Focus-ring width (operability doc), not a scale step.',
  },
};

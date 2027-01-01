// The JavaScript that runs in the page, letter for letter that of
// ../../../flutter_web_drive/semantics.py: a test compares them.

/// Turns the semantics on; asking twice does no harm. `on`, `clicked` or
/// `missing` (Flutter has not booted).
const String enableJs = '''
(() => {
  if (document.querySelector('[id^="flt-semantic-node-"]')) return 'on';
  const p = document.querySelector('flt-semantics-placeholder');
  if (!p) return 'missing';
  p.click();
  return 'clicked';
})()''';

/// Whether Flutter has booted.
const String flutterReadyJs = '''
!!document.querySelector('flt-semantics-placeholder, flt-semantics-host')''';

/// Whether a text field has the focus.
const String focusJs = '''
(() => {
  const e = document.activeElement;
  return !!e && (e.tagName === 'INPUT' || e.tagName === 'TEXTAREA' || e.isContentEditable);
})()''';

/// The viewport in CSS pixels.
const String viewportJs = '''
[innerWidth, innerHeight]''';

/// One record per semantics node.
///
/// The own label of a node is its aria-label, else its direct text and `<span>`
/// children; nodes below it are listed on their own. The value is that of the
/// field, aria-valuenow or aria-description. A password field gives asterisks,
/// never its value.
const String collectJs = '''
(() => {
  const flagsOf = (e) => {
    const a = (n) => e.getAttribute(n);
    const f = [];
    if (a('aria-current') && a('aria-current') !== 'false') f.push('current');
    if (a('aria-selected') === 'true') f.push('selected');
    if (a('aria-checked') === 'true') f.push('checked');
    if (a('aria-checked') === 'mixed') f.push('mixed');
    if (a('aria-pressed') === 'true') f.push('pressed');
    if (a('aria-expanded') === 'true') f.push('expanded');
    if (a('aria-disabled') === 'true' || e.disabled) f.push('disabled');
    if (document.activeElement === e) f.push('focused');
    return f;
  };
  return [...document.querySelectorAll('[id^="flt-semantic-node-"]')].map((e) => {
    const field = e.matches('input,textarea')
      ? e : e.querySelector(':scope > input, :scope > textarea');
    let own = '';
    for (const c of e.childNodes) {
      // Plain Text widgets render as a bare text node or a scaled <span>.
      if (c.nodeType === 3) own += c.textContent;
      else if (c.tagName === 'SPAN' && !c.id.startsWith('flt-semantic-node-')) own += c.textContent;
    }
    const flags = flagsOf(e);
    if (field && field !== e) for (const x of flagsOf(field)) if (!flags.includes(x)) flags.push(x);
    const r = e.getBoundingClientRect();
    const fieldLabel = field && (field.getAttribute('aria-label') || field.placeholder);
    let value = e.getAttribute('aria-valuenow') || e.getAttribute('aria-description') || '';
    if (field) value = field.type === 'password' ? '*'.repeat(field.value.length) : field.value;
    return {
      id: Number(e.id.slice(18)), tag: e.tagName.toLowerCase(),
      role: e.getAttribute('role') || (field ? 'textbox' : ''),
      label: (e.getAttribute('aria-label') || fieldLabel || own || '').trim(), value,
      x: Math.round(r.x), y: Math.round(r.y), w: Math.round(r.width), h: Math.round(r.height),
      tappable: e.hasAttribute('flt-tappable'), flags,
    };
  });
})()''';

/// Called with a base64 PNG: its size, its distinct colours (up to a cap) and
/// the standard deviation of its luminance.
const String imageStatsFn = '''
(async (b64) => {
  const bin = Uint8Array.from(atob(b64), (c) => c.charCodeAt(0));
  const bmp = await createImageBitmap(new Blob([bin], {type: 'image/png'}));
  const g = new OffscreenCanvas(bmp.width, bmp.height).getContext('2d');
  g.drawImage(bmp, 0, 0);
  const d = g.getImageData(0, 0, bmp.width, bmp.height).data;
  const seen = new Set();
  let s = 0, s2 = 0;
  for (let i = 0; i < d.length; i += 4) {
    const l = 0.299 * d[i] + 0.587 * d[i + 1] + 0.114 * d[i + 2];
    s += l; s2 += l * l;
    if (seen.size < 100000) seen.add((d[i] << 16) | (d[i + 1] << 8) | d[i + 2]);
  }
  const n = d.length / 4, mean = s / n;
  return {w: bmp.width, h: bmp.height, colours: seen.size,
          stddev: Math.sqrt(Math.max(0, s2 / n - mean * mean))};
})''';

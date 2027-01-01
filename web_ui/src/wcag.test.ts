// @vitest-environment node
// WCAG 2.2 level AAA, measured: a shade that fails a ratio fails here, whatever
// the token table says.
import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

type Rgb = readonly [number, number, number];

const read = (name: string): string => readFileSync(new URL(name, import.meta.url), "utf8");
const tokens = read("tokens.css");
const controls = read("components-controls.css");
const surfaces = read("components-surfaces.css");

const INK: Rgb = [33, 29, 27];
const WHITE: Rgb = [255, 255, 255];

function rgb(hex: string): Rgb {
  const part = (at: number): number => Number.parseInt(hex.slice(at, at + 2), 16);
  return [part(1), part(3), part(5)];
}

function luminance(color: Rgb): number {
  const [r, g, b] = color.map((value) => {
    const part = value / 255;
    return part <= 0.04045 ? part / 12.92 : ((part + 0.055) / 1.055) ** 2.4;
  }) as [number, number, number];
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

function ratio(one: Rgb, two: Rgb): number {
  const [low, high] = [luminance(one), luminance(two)].toSorted((a, b) => a - b) as [number, number];
  return (high + 0.05) / (low + 0.05);
}

/** `over` at `alpha` on `under`. */
function film(over: Rgb, under: Rgb, alpha: number): Rgb {
  const at = (index: 0 | 1 | 2): number => over[index] * alpha + under[index] * (1 - alpha);
  return [at(0), at(1), at(2)];
}

const split = tokens.indexOf("prefers-color-scheme: light");
const darkHalf = tokens.slice(0, split);
const lightHalf = tokens.slice(split);

function theme(half: string): (name: string) => Rgb {
  return (name) => {
    const line = new RegExp(String.raw`--${name}: (#[\da-f]{6});`);
    const hex = line.exec(half)?.[1];
    if (hex === undefined) throw new Error(`no --${name}`);
    return rgb(hex);
  };
}

const ROLES = ["accent", "success", "warning", "danger"] as const;
const SURFACES = ["bg", "surface-1", "surface-2"] as const;
/** The film of a pressed control, the strongest there is. */
const PRESS = 0.14;

describe.each([
  ["dark", theme(darkHalf)],
  ["light", theme(lightHalf)],
])("%s theme, WCAG 2.2 AAA", (_name, color) => {
  it.each(SURFACES)("reads at 7:1 on --%s, at rest and pressed", (surface) => {
    for (const name of ["text", "text-muted", "accent-text", "info", ...ROLES]) {
      expect(ratio(color(name), color(surface)), name).toBeGreaterThanOrEqual(7);
    }
    const text = color("text");
    const pressed = film(text, color(surface), PRESS);
    expect(ratio(text, pressed)).toBeGreaterThanOrEqual(7);
  });

  it.each(ROLES)("labels a --%s fill at 7:1, at rest and pressed", (role) => {
    expect(ratio(color("on-fill"), color(role))).toBeGreaterThanOrEqual(7);
    const pressed = film(INK, color(role), PRESS);
    expect(ratio(color("on-fill"), pressed)).toBeGreaterThanOrEqual(7);
  });

  it.each(ROLES)("reads at 7:1 on a wash of --%s, with an icon at 3:1", (role) => {
    const wash = film(color(role), color("surface-1"), 0.16);
    expect(ratio(color("text"), wash)).toBeGreaterThanOrEqual(7);
    expect(ratio(color(role), wash)).toBeGreaterThanOrEqual(3);
  });

  it.each(SURFACES)("shows the edge of a control and the focus ring at 3:1 on --%s", (surface) => {
    expect(ratio(color("border-control"), color(surface))).toBeGreaterThanOrEqual(3);
    expect(ratio(color("focus-ring"), color(surface))).toBeGreaterThanOrEqual(3);
  });
});

describe("the components, WCAG 2.2 AAA", () => {
  it("edges every control with the control line, never with the quiet one", () => {
    expect(controls.match(/var\(--border\)/g)).toHaveLength(3); // tracks of a slider, line of the tabs
    expect(controls.match(/1px solid var\(--border-control\)/g)).toHaveLength(6);
  });

  it("reads on a white photo", () => {
    const alpha = Number(/\.on-image \{[^}]*rgb\(33 29 27 \/ (\d+)%\)/.exec(controls)?.[1]) / 100;
    expect(ratio(theme(darkHalf)("on-scrim"), film(INK, WHITE, alpha))).toBeGreaterThanOrEqual(7);
  });

  it("films a fill with ink, and quiet text turns plain under a film or on a wash", () => {
    expect(surfaces).toMatch(/\.btn-primary, \.btn-danger, \.fab, \.on-image\) \{\s*--film: rgb\(33 29 27\);/);
    expect(surfaces.match(/--text-muted: var\(--text\);/g)).toHaveLength(2);
    expect(surfaces).not.toMatch(/mix\(in srgb, currentcolor/);
  });

  it("gives a select and the thumb of a range 48 px to hit", () => {
    expect(controls).toMatch(/select:where\([^{]*\{[^}]*min-height: 48px;[^}]*border-block-width: 8px;/);
    expect(read("range-slider.css")).toMatch(/\.slider-thumb::after \{[^}]*inset: -19px;/);
  });

  it("keeps a picked thing visible in high contrast mode", () => {
    expect(surfaces).toMatch(/@media \(forced-colors: active\)[\s\S]*background-color: Highlight;/);
  });
});
